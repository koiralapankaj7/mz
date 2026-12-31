# Changelog

## 0.4.0

### Breaking changes

- Needs Dart 3.13 and Flutter 3.47.

**Rows, groups and data**

- `groupEndOf` is removed from `MzTableDelegate` and `MzTableBuilderDelegate`.
  Hand the rows of groups over as `rowRuns`, for example
  `MzTableRowRuns.build((add) { add(1, kind: const MzTableRowKind.group(level:
  0)); add(n); })`. New data and expanding then cost the groups, not the rows.
  `rowKindAt` with `groupRowOf` still works, but reads every row of new data,
  and `groupRowOf` must name the group of every row that is in one.
- A delegate with a `dataVersion` changes it when `isRowEnabled` or
  `hiddenRowKeys` give another answer, or passes another
  `MzTableSelection.selected` object.
- Every row has its declared height from the first layout, also with an open
  detail, so jumps and the scroll range are exact.
- The heights of another `itemExtentBuilder` show at once.

**Selected cells**

- `MzTableController.range` holds the selected cells as one list, `ranges`,
  which every command reads. A cell is a range of one cell, a column a range
  over all rows:
  - `selectColumn('b')` is `setRange(const MzCellRange.column('b'))`, and
    `selectCell(4, 'c')` is `setRange(const MzCellRange.cell(4, 'c'))`. Select
    several with `setRanges`, take one out with `remove`, all with `clear`
    (`clearRanges` before).
  - `columns` and `isColumnSelected` are the ranges with `MzCellRange.isColumn`;
    `cells` and `isCellSelected` are the ranges that hold the cell.
  - Ranges follow their rows by key and their columns by id, so a sort or new rows
    never put them over other records.
  - A plain arrow key selects the cell it moves to, also with
    `MzTableSelection(range: false)`. A move to a group row, or to a column that
    may not be selected, leaves the ranges as they are.
- Disabled rows and columns without `MzColumnAction.select` are never copied,
  cut, cleared, filled or pasted into, however the selection was made. Add
  `MzColumnAction.select` to the `actions` of a column whose cells may be
  copied.
- "select all", the header checkbox and the box of a group speak for the rows of
  closed groups and tree branches too, once the delegate names them: added
  `MzTableDelegate.hiddenRowKeys`, also a parameter of `MzTable.builder`,
  `MzSliverTable.builder` and `MzTableBuilderDelegate`. A delegate that does not
  name them keeps selecting the rows shown. Copy, cut, clear and paste act on
  shown rows only.
- "select all" over the loaded rows reports their keys as
  `MzRowSelectionChange.selected`, and unticking the box reports `deselected`.
  `applyTo` needs neither `keys` nor `selectable` any more: remove them. Only
  `MzSelectAllScope.all` reports `allExcept`, and only it reads
  `selectableRowCount`.
- `MzSelectionMode.multiple` is `MzSelectionMode.multi`.

**Copy, paste and fill**

- `MzCellClear` and `MzCellCut` name every cell to empty in `cells`: the index of
  each row with the ids of its columns, as the table shows them. Both need it when
  they are created: `MzCellClear(ranges, cells: ...)`. Empty these cells instead of
  those between the ends of `ranges`: with pinned, disabled or moved columns these
  can be others.
- `MzCellPaste` names every cell to write: `values[i][j]` goes into row
  `targetRows[i]` of column `targetColumns[j]`, and a `null` is a cell to leave
  alone. Lines past the last row are in `overflow`. Both lists are required to
  create one. A line can be longer than `targetColumns`: stop there.
- `MzTableEditing.onFill` is called once per fill. `MzCellFill` has `sourceRows`
  and `targetRows`, the enabled data rows to read and to write in fill order,
  and `sourceColumns` and `targetColumns`, which leave out the columns the user
  may not select. `target` always holds the source and spans the rows and
  columns skipped. Fill `targetColumns[j]` from `sourceColumns[j]`, and write
  all of them in one step: a write can sort the rows, and the indices name them
  as they were before it.
- `mzFillRange` is generic and keeps `null` cells: a grid of `String` gives a
  grid of `String` as before.

**Editing**

- A cell left as it was found keeps its stored value and is neither parsed nor
  validated. Write a cell's value only when `MzCellEditEnd.changed`.
  `MzRowEditEnd.values` has only the changed columns and can be empty. It also
  has the values of a row ended with Escape: do not save them when `cancelled`.
- A text its column cannot parse is reported as the value of its cell instead of
  `null`, so clearing it is a change.
- `MzEditDraft.initialText` is always the cell's own text; `typed` is the text
  that began the edit.
- `MzCheckboxBuilder` takes a `bool?`; `null` is a cell without a value. A
  custom checkbox editor in row mode commits with `picked: true`.
- In a column that shows times, the result of `MzTableSlots.showDatePicker` is
  taken as it stands. A picker that asks for a day alone returns the new
  `MzDatePickerDetails.valueOn(day)` to keep the time.

**Gestures, drags, texts and themes**

- The callbacks of `MzTableGestures` return a `MzGestureResult`: `forwarded`
  lets the table go on with what it does by itself, such as selecting the row,
  `handled` stops that. Add `return MzGestureResult.forwarded;` to keep what a
  callback did before.
- A drag of a row, a column or a column edge always reports its end. When its
  row, column, feature or table goes away, `onReorder` and `onResize` get one
  cancelled end after that frame; they used to hear nothing. The page can be
  gone by then: check `mounted` before `setState`.
- `MzTableLocalizations` has `severalSelections`, what a table says when a copy,
  cut or paste cannot act on cells picked far apart. A class that implements it
  adds the text; one that extends `DefaultMzTableLocalizations` has it.
- `material.dart` and `timeline_material.dart` are built on
  `package:flutter/material.dart` instead of `package:material_ui`, which is no
  dependency any more. `ThemeData`, `ColorScheme`, `TextTheme` and
  `InputDecoration` in their API are Flutter's. An app on `package:material_ui`
  puts that package's `MaterialUiCompatibilityBridge` above
  `MzMaterialTableTheme` or `MzMaterialTimelineTheme`, for example in
  `MaterialApp.builder`, and a `Material` of `package:flutter/material.dart`
  around the tables.
- `copyWith` of the theme, style and configuration classes (`MzTableThemeData`,
  `MzTableCellThemeData`, `MzTableHeaderCellThemeData`, `MzTableRowThemeData`,
  `MzTableBorder`, `MzCellStyle`, `MzRowStyle`, `MzTableScrollbars`,
  `MzTablePinning` and others): an explicit `null` clears, an omitted argument
  keeps, a wrong type throws a `TypeError`. `MzTableSemanticsLabels.merge` keeps
  its fallbacks. `MzColumn.copyWith` is unchanged.
- `MzTableTree.indent` is null by default and follows the theme.

### Added

**Rows and columns**

- `MzTableRowRuns`, whose `level` tells rows that belong to a parent group or to
  none. A group row pins and decorates its own rows only.
- `MzTableController.rekeyRows`: the cursor, the cell ranges, an open editor, a
  menu, a drag and the state of the row's widgets stay on a row that gets
  another key.
- `MzTableNavigation.nextFocusableRow`, for an app that knows the next row the
  focus may enter. The arrow keys, Tab and Ctrl/Cmd+End cross any number of rows
  it may not enter.
- `MzCellRangeController.hasSelection` and `MzCellRangeController.cellCount`,
  which counts each selected cell once across columns, ranges and single cells,
  and `MzTableController.columnPlan`, the columns of the attached table as they
  lie (`MzColumnPlan`), for a status bar, a column panel or a banner around the
  table. It is `null` while no table is attached.
- `MzTableController.selectedCells`, the selected cells as the table shows them:
  the index of each row with the ids of its columns, for a sum or a toolbar.
- `MzColumnPlan.dataLeavesAt`, which returns visible data columns (skipping row
  number and checkbox columns) in display order.
- `MzSliverTable.emptyFillsViewport`, allowing an empty view inside a
  multi-sliver scroll view to size to its content instead of filling the
  viewport.
- `MzDefaultTableController.columnId` can be left out: the controller is then
  the one of every table below.
- `MzTableController.isDisposed`.
- `MzPinShadowPainter`, the type of `MzPinShadow.painter`.

**Copy, paste and fill**

- `MzCellPaste.sourceAt` returns the value behind a pasted text (`MzCopiedCell`)
  when the cells were copied from a table of the same app, so a paste loses
  nothing that a column's format leaves out.
- `mzParseTsv` and `mzToTsv`, the text of copied cells and back.
- `MzCellFill.series` tells whether a fill may continue a series, and
  `MzCellFill.covered` lists covered cells of merged spans to skip. Ctrl/Cmd+D
  now copies the cells as they are, as spreadsheets do.

**Timeline**

- **A timeline (Gantt) column**, in barrels of its own so that a table without
  one ships none of it.
  - `package:mz_table/timeline.dart`: `MzTimeline`, `MzTimelineController`,
    `MzTimelineHeader`, `MzTimelineWheelZoom`, `MzTimelineBar`, `MzTimelineSpan`,
    `MzTimelineLane`, `MzTimeScale`, `MzTimeUnit`, `MzTimeZoom`,
    `MzTimelineEditing`, `MzTimelineBarChange`, `MzTimelineLinkChange`,
    `MzTimelineHoverCardBuilder`, `MzTimelineTouchDrag`, `MzTimelineLinks`,
    `MzTimelineLink`, `MzTimelineLinkType`, `MzTimelineRowOf`,
    `MzTimelineLinkCallback`, `MzTimelineTheme`, `MzTimelineThemeData`,
    `MzTimelineLocalizations`, `DefaultMzTimelineLocalizations`,
    `MzTimelineSemantics`, `MzTimelineSemanticsResolver`,
    `MzTimelineSemanticTarget`, and the helpers for whole days `mzDayOf`,
    `mzDateOfDay`, `mzWeekdayOf` and `mzIsoWeekOf`.
  - `package:mz_table/timeline_material.dart`: `MzMaterialTimelineTheme` and
    `MzTimelineThemeExtension`.
  - `skills/mz-table-timeline/SKILL.md` describes it for coding agents.

**Semantics and texts**

- **Semantics of your own**, for example identifiers for tests, without a
  wrapper around every row. A resolver is called only while semantics are on,
  and what it leaves out keeps the label, the actions and the structure of the
  table.
  - `semantics` and `semanticsId` of `MzTable`, `MzTable.builder`,
    `MzSliverTable` and `MzSliverTable.builder`, and `MzTableSemantics` for all
    tables below it (`merge`, `of`, `maybeOf`, `scopeIdOf`).
  - `MzTableSemanticsResolver`, a `MzSemanticsResolver<MzTableSemanticTarget>` of
    `mz_slivers`; its `identity` tells when one written inside `build` is the
    same. `MzTableSemanticTarget` says what is asked for: `MzTableRootTarget`,
    `MzTableHeaderRowTarget`, `MzTableHeaderBandTarget`,
    `MzTableHeaderCellTarget`, `MzTableHeaderResizeTarget`,
    `MzTableHeaderCheckboxTarget`, `MzTableFilterRowTarget`,
    `MzTableFilterFieldTarget`, `MzTableRowTarget` (`MzTableRowSemanticKind`),
    `MzTableCellTarget`, `MzTableRowCheckboxTarget`,
    `MzTableRowDragHandleTarget`, `MzTableRowDetailsTarget`,
    `MzTableCellEditorTarget`, `MzTableColumnMenuTarget`,
    `MzTableColumnPanelTarget`, `MzTableContextMenuTarget` and
    `MzTablePagerTarget` (`MzTablePagerControl`).
- A screen reader hears a name for the drag handles of rows
  (`MzTableLocalizations.moveRow`) and for a header with an empty title
  (`MzTableLocalizations.untitledColumn`).
- A checkbox column without a title is named by
  `MzTableLocalizations.selectionColumnTitle`.
- `MzTableLocalizations.filterNoMatches`, what the value list of a filter says
  when a search finds nothing.

### Changed

**Speed**

- Widget-cell data rows pre-mount their visible cells during initial element
  mount using a shared table-level window memo and flat child list, avoiding
  redundant layout-callback passes and per-row map allocations on mount and far
  jumps.
- The rows of a delegate with `rowKindAt` are read once each when they change,
  not up to six times, and a cell range over 1,000,000 rows takes about a fifth
  of the time.
- A row of a declared height lays its texts out when they are first painted. The
  rows just above and below the view cost no text layout, so typing in a filter,
  jumping and resizing a column take less time per frame.
- A web app whose tables have no selection, editing or row drags ships about 8
  KB (gzip) less JavaScript.
- Ticking a row reads the rows on screen only, however many rows are ticked. The
  header checkbox reads all of them only when every one is ticked.
- The first sideways scroll of a table with pinned columns makes one gradient,
  not one per row.

**Keyboard and focus**

- `Escape` asks what is open beside the table to close (`MzDismissIntent`)
  before it drops the selected cells. A menu that a cell opened comes first,
  then a control of a cell gives the keyboard back to the table, also one away
  from the focused cell. However long the key is held, it does one of these, or
  ends a drag (a row, a column, the fill handle or a timeline bar), and nothing
  around the table hears the rest.
- Column edges can be moved with Alt+Left and Alt+Right without `navigation`.
  The keys resize the column whose header was pressed, also after it moved, and
  the first column that can be resized while that one cannot. An edge that is
  covered by a pinned column takes no press.
- Alt+Shift+Down and Up go on past a disabled row, and Ctrl/Cmd+D no longer
  reads from one.
- Filter boxes can be reached with the Up arrow when no row matches. A text that
  was typed but not reported yet is dropped when the filter row is hidden.
- Shift+click also selects a range of rows where the delegate has no
  `indexOfRowKey`.
- `Escape` on a timeline link gives the focus back to the cell it came from, and
  holding the key does nothing more.
- When the app moves the focus to another widget in `onEdit`, it stays there. An
  open editor takes the keyboard again whenever the table gets it back.
- The focus stays where the user moved it when a group opens in the same moment.

**What ends an edit, and what does not**

- A press on another cell of the row goes on with the row's edit, as Tab does.
- A press on a column header that ends an edit gives the keyboard to the table,
  also when the editor is a `TextField`, which drops the focus as a mouse goes
  down.
- A press outside the table, or code that moves the focus, closes an open option
  list and ends its edit, as in a text editor. A press right under the table
  ends the open edit.
- A press on something that covers the table, or beside its visible part, ends
  the open edit. So does a press that opens a dialog as the pointer goes down.
- What the user picks in a `DropdownMenu`, a `MenuAnchor` or an `Autocomplete`
  in a cell editor of your own is saved; the press ended the edit before. Around
  an `OverlayEntry` of your own put a `TapRegion` with the `groupId` of one
  around the editor.
- An edit goes on while a dialog or another route is over the page, whichever
  way it was opened: what the user picks in a dialog that a button of the cell
  opens is saved by touch too. To end the edit first, call
  `MzTableController.endEdit`.
- The arrow button of a menu in a cell keeps the edit open. A press on a text
  field that takes no focus ends it. One on a button in a `TextFieldTapRegion`
  goes on with the edit of a text field, also when another text field is in that
  region.
- Without row keys an open edit belongs to the index of its row, and ends only
  when the number of rows changes. The debug report says so.
- An open option list stays open, and a picked date reaches its cell, while rows
  sort.
- An open edit no longer takes the focus back after a scroll, a sort or a
  rebuild.
- An editor that code opened out of sight no longer takes the focus from the
  field the user went to.

**Values of an edit**

- While a row is edited it holds each value the user gave to the end, also when
  the app does not stage it. Cells, copies, tooltips and merged cells show it,
  and the next change starts from it. When the app answers `onEdit` before the
  table builds next, by staging the cell or storing another value, the app's
  value counts instead. A stored value that changes later does not take the
  user's away. To refuse a value, return an error from `validate`.
- `MzRowEditEnd.values` has the checkboxes, options and dates picked in the row,
  also when the app did not stage them.
- Picking an option, a date or a checkbox state is a change when it differs from
  the value the cell holds by then, not from the one the edit began with. A date
  picker opens on the day the editor shows.
- `MzTableEditing.validateRow` gets the values of all columns of the row, with
  the open changes laid over them.
- An app may sort its list in `onEdit`: Tab, Enter and a press go on to the row
  they were aimed at.
- A staged value of a choice column is that value, never the label of another
  option.
- A press on a shown checkbox toggles only that checkbox.

**Dates**

- A date typed or picked in a column that shows only the day is the day the cell
  then shows, also when it stores UTC and shows local time. The cell keeps its
  time of day and its time zone.
- A column that shows only a month or a year keeps the day the user picks, and
  the picker opens on the day the cell holds.
- A date of a class of your own, such as one with a time zone, stays in its
  class and zone in the date editor and when a timeline bar is moved.
- A column of weeks, months, quarters or years shows the period of the day it
  was given in any time zone.

**Look and layout**

- The header, the filter row and frozen rows stay pinned as long as any space is
  left for other rows. Overlays follow the rows that are pinned.
- A pinned row behind a nested group pins with its own group, at any level, and
  a pinned row that ends a group only while the group is in view.
- The text of the table follows the bold text and text spacing settings of the
  system, and these win over the styles of the theme, a column, a row and a
  cell.
- Right-aligned numbers that do not fit are cut at their start edge, with an
  ellipsis, and the first character of a cut text shows.
- Flex columns that are pinned share the space left as the others do, also when
  one reaches its smallest or largest width. A `fit` column has the width of its
  sample, wherever the table starts to scroll, and measures again when fonts
  load.
- Long option lists build only the options in view. An option is as high as its
  text, the list opens at the current one in a window of any height, and a
  screen reader hears how many there are. The arrow keys go on from the focused
  option however far the list was scrolled, and stop at the first and the last
  one.
- An open editor has the padding of its cell once, and its text stays centered
  in low rows, also at large text scales and in tall scripts. A cell too narrow
  for its text at such a scale shows the start of it instead of nothing.
- A tooltip with controls inside stays open while the pointer moves to it, and
  stays within the view.

### Fixed

**Rows, groups and pins**

- Shared `_guideGlow` and `_savingController` animation controllers are now
  stopped during lifecycle updates and disposed only in `State.dispose()`,
  preventing use-after-dispose errors when mounted rows detach listeners.
- Fixed CanvasKit GPU `ui.Shader` leaks in `MzPinEdgePainter`,
  `_RenderMzHorizontalViewport`, and row fill/gradient painting, retained the
  ghost column-drag `OpacityLayer` via a `LayerHandle`, hoisted table-level
  tree-guide branch bitmasks and cached static branch shaders, prevented
  `MzTextCache` multi-width boxed single-line eviction thrashing, memoized
  grouped `sectionDecoration`/`sectionSpacing` builders, short-circuited
  `hitTestCells` on painted-text rows, and eliminated per-frame `Paint`/list
  allocations in checkbox painting, `MzColumnPlan.hasMinimized`,
  `MzColumnSolution.stuckWidths`/`columnAt`, `RenderMzRowShape`, and
  `MzEdgeAutoScroller.stopAutoScroll()`.
- Pinned rows of a group stopped pinning at a nested group that does not pin
  (`MzRowPin.none`, or `MzTableGrouping(pinned: false)`).
- A row of automatic height kept its height when a text changed in a
  `drivesHeight` column scrolled out of the window.
- The table broke when tree guides were taken away in the same update in which
  keyboard navigation, a menu or tooltips came or went.
- Editors and widget cells of a row that moves are kept, not built again.
- Tree guides without a color take `MzTableToggleThemeData.guideColor` also in a
  table that names their style.
- The box of the last group no longer ticks the rows below it that are in no
  group.
- The header checkbox is disabled when there is no row to select.
- `MzTableController.cellRect`, and tooltips and menus with it, took a leading
  pinned cell for visible that lies under the trailing pins of a table too narrow
  for both. It returns the part that shows.

**Selected cells and tables side by side**

- After Tab or Enter out of an editor, and after every other move of the cursor,
  copy, cut, paste and Delete act on the cell the cursor is on (`onRangeChanged`
  fires for Tab/Enter out of an editor, and arrow keys update the range before
  firing `onCursorChanged`). Programmatic cursor moves out of the selection
  select their cell without firing `onRangeChanged`.
- Delete, Cut, Copy, Paste and Fill no longer act on a stale off-cursor range
  or ticked rows when the cursor sits on a header row, a group/non-data row, or
  an unselectable column in cell focus (ticked-row commands still work from the
  checkbox column when no cell range is active, and clicking a selectable
  column header clears a stale off-cell cursor).
- A merged cell counts once in copy, cut, clear, paste, fill and the status bar
  (including side-entry ranges), and cells covered by a span keep their values.
- Range listeners are also notified when a column inside a selection is hidden
  or shown, and once when a pre-layout selection receives its viewport width.
- Context menus and column menus (including app-supplied menus) receive keyboard
  focus on open and restore it on close via `MzMenuFocus`.
- Totals footer labels are placed in the first data column without a total (not
  row number or checkbox columns), totals for columns without `aggregate` are
  shown, and footer/group-row labels no longer duplicate when a narrow table
  widens.
- Value checklists list `NaN` once with its count.
- In a table too narrow for all its pinned columns, "select all", Ctrl/Cmd+click,
  cut, Delete and the status bar took other columns than the ones shown selected.
- A cell range no longer takes in a row that a sort put between its end rows. A
  range that the sort tears apart goes back to its anchor cell.
- Moving a column splits a range that would otherwise take in a column that was
  not selected. A range whose columns are all taken away ends.
- A range set in code keeps a column that moves in the same build.
- Pasting one value or a small block into a very large selection fills all of
  it. Above 100,000 cells only one cell was written. When a paste replaces the
  selected range and the cursor sits outside the pasted cells, the cursor moves
  to the top-left pasted cell.
- Reordering columns inside a column group or merged span no longer slides
  unmoved multi-column cells out of alignment.
- Tables that share an `MzTableController` no longer end or move the cursor, the
  open edit or the ranges of each other: these belong to the table the user is
  in.
- The keys of a table inside a detail or a cell act on that table, no longer on
  the one around it, and only one of the two has an open editor.
- Shift+Tab into a scrolled table no longer scrolls it, nor does the end of an
  edit in a table inside a cell scroll that table.

**Touch**

- A finger or a stylus that rests on a cell and then scrolls no longer moves the
  cursor, replaces the selection, or opens or ends an edit.
- In a phone browser a touch no longer leaves a row, a resize handle, a timeline bar
  or a link hovered.
- The side sheet of the Material slots ends above the on-screen keyboard.

**Drags**

- New data during a drag of a row ends the drag with `MzRowReorderEnd(cancelled:
  true)`.
- A drag of a column and a change of its width no longer run at the same time,
  and both end when the column goes.
- The first pixel of a narrow pinned column resizes that column, not the one it
  covers.

**Texts, themes and semantics**

- A text the engine cannot lay out (half of an emoji) leaves only its own cell
  blank, and the error names its row and column, once, also when its column is
  scrolled out of the window. The whole row was blank before.
- Right-aligned text ends at one edge in all rows.
- From right to left a negative number shows its minus in front, in cells, totals,
  tooltips, the status bar and the number editor.
- The alignment and padding in the `cellStyle` of a header or band theme apply.
- `MzColumn.richText` with a `WidgetSpan` says what to use instead.
- With sorting plus column resizing or reordering, the sort tap and the label of
  a header cell are on one semantics node.
- The actions to move a column are on the same semantics node as its header.
- A text that an input method is still composing is replaced as a whole.
- The number editor can hold NaN and infinity.
- The number editor (`MzColumnType.number`) preserves the user's raw text
  instead of silently stripping disallowed characters, so invalid formats such
  as `"(5)"`, `"50%"`, `"0x10"`, and non-ASCII digits are rejected through
  validation rather than coerced into another number or `null`.
- The set filter of the Material dialog finds `NaN`, and theme animations that
  overshoot stay within valid colors and sizes.
- The checkbox of a row is named by `MzTableLocalizations.selectRow` for screen
  readers. A translation of it had no effect.

**Timeline**

- The progress of a timeline bar has a contrast of at least 3:1 on the bar under
  `MzMaterialTimelineTheme`.
- Timeline links to rows above the view show, also when those rows are lower
  than the usual row. A table with a timeline can move to another place in the
  widget tree within a frame.

## 0.3.0

* **Non-blocking, customizable, zero-cost cell saving visual system**:
  - Added pure-widgets public types `MzCellSavingStyle` (`none`, `line`, `shimmer`, `spinner`, `dot`) and `MzCellSavingPainter` exported from `package:mz_table/mz_table.dart`.
  - Added `saving` (`Map<Object, Set<Object>>`), `savingStyle`, and `savingPainter` to `MzTableEditing`, plus `isSavingAt(Object rowKey, Object columnId)` on `MzCellMarks` for zero-widget-rebuild saving updates via `changedRowKeys`.
  - Added full theme customization on `MzTableCellThemeData` (`savingColor`, `savingStyle`, `savingAlignment`, `savingThickness`, `savingSize`, `savingPeriod`, `savingPainter`) with `fromTokens`, `copyWith`, `merge`, `lerp`, equality, and diagnostics.
  - Shared a single table-level `AnimationController` that runs only while cells are saving and animations are enabled (0 active tickers when idle, `MzCellSavingStyle.none`, or reduced motion `MediaQuery.disableAnimations`, with static non-animated fallbacks, RTL-aware painting, and screen-reader `MzTableLocalizations.savingCell` semantics). Saving cells never block active sibling `EditableText` focus and remain immediately re-editable.
* **Fast 10-key spreadsheet keyboard entry (`MzTableEditing`)**:
  - Added `MzEnterMove` (`stay`, `down`, `nextEditable`) and `MzTableEditing.enterMove` (default `MzEnterMove.stay`) to advance focus after committing a cell with Enter.
  - Added `MzTableEditing.tabToEditable` (default `false`) to skip read-only and feature columns on `Tab` / `Shift+Tab` in Enter mode.
  - Added `MzEditTrigger` (`focusedTap`, `tap`, `doubleTap`, `manual`) with `MzTableEditing.trigger` (default `MzEditTrigger.focusedTap`) and `MzTableEditing.selectAllOnEdit` (default `false`) for 1-click editing and instant replacement selection.
* **Headless custom editor host (`MzCellEditorHost` & `MzCellEditorController`)**:
  - Added `MzCellEditorHost`, `MzCellEditorController`, and `MzCellEditorHostBuilder` so any caller widget (text field, stepper, dropdown, date picker, or design-system input) automatically gets cell auto-focus, `Tab`/`Shift+Tab`/arrow/`Escape`/`F2` keyboard navigation, window-switch-safe focus-loss commit, outside-tap commit, optional `editorStyle` boxing, and optional inline validation error popover.
* **Interactive customizable cell tooltips & automatic saving status (`MzCellTooltips`)**:
  - Added `MzCellTooltipDetails` and `MzCellTooltipBuilder` with `MzCellTooltips.builder`, `interactive`, and `exitDuration` so callers can render custom rich or interactive hover popovers (e.g. `[Retry]` / `[Revert]` actions on failed saves) with a hover bridge that keeps the popover alive while moving the pointer onto it and dismisses immediately on leave or edit start; zero cost when unused.
  - Automatically surfaced `MzTableLocalizations.savingCell` in cell tooltip messages and `MzCellTooltipDetails.isSaving` while a cell is saving.
* **Native pointer text selection on `MzCellTextEditor`**:
  - Implemented `TextSelectionGestureDetectorBuilderDelegate` in pure `package:flutter/widgets.dart` so the default `MzCellTextEditor` supports click-to-place-caret, drag-to-select, double-click word/number selection, triple-click select-all, and Shift+click selection extension out of the box.
* **Themeable canvas-painted editable cell affordance & `InputDecoration` adapter**:
  - Added `MzCellStyle.inputField(...)` (supporting outlined and `underlined` boxes, `fillColor` / `hoverFillColor` / `disabledFillColor`, `borderColor` / `hoverBorderColor` / `disabledBorderColor`, `borderRadius`, `padding`, `textStyle`, and `cursor`) and `MzTableCellThemeData.editableCellStyle` / `editableCellInset` (null by default, zero cost when unused) to paint resting and hovered input-field boxes directly on canvas for enabled editable cells without mounting extra widgets.
  - Added `mzCellStyleFromInputDecoration(BuildContext context, {InputDecoration? decoration})` in `package:mz_table/material.dart` to convert any Material `InputDecoration` (`OutlineInputBorder`, `UnderlineInputBorder`, `InputBorder.none`, `enabledBorder` / `focusedBorder` / `disabledBorder`, `filled` / `fillColor`, `hoverColor`, `contentPadding`) resolved over `Theme.of(context).inputDecorationTheme` into a 120 FPS canvas `MzCellStyle`.

## 0.2.2

* **Animated theme & editing lifecycle fixes**:
  - Clamped `MzTableTokens.lerp` (`spacing`), `MzTableRadii.lerp` (`small`/`medium`/`large`), and `MzTableMotion.lerp` (`short`/`medium`/`long`) to `>= 0` so overshooting animation curves (e.g. `Curves.easeInBack`) never produce negative padding or duration crashes.
  - Cleared active cell/row edits and drafts on table-owned controllers (`controller: null`) when `editing` is disabled or the edited column loses its editor mid-edit, preventing stale zombie editors from reappearing when editing is re-enabled.
  - Updated `mz_slivers` dependency to `^0.2.2`.

## 0.2.1

* **Pure-widgets core & decoupled Material token adapters**:
  - Removed `cupertino_ui` from runtime `dependencies` completely; core
    `package:mz_table/mz_table.dart` (including `MzTableTokens` and
    `MzTableIcons`) is now 100% pure `package:flutter/widgets.dart` with zero
    Material or Cupertino imports.
  - Moved Material token adapters to `package:mz_table/material.dart`
    (`mzTableTokensFromMaterial`, `mzTableColorsFromColorScheme`,
    `mzTableTypographyFromTextTheme`), automatically derived by
    `MzMaterialTableTheme` when no explicit tokens are provided, while keeping
    the Material layer on Flutter 3.47+/3.50+ `package:material_ui`.
* **Tree guide shader, lifecycle, indent & hit-testing hardening**:
  - Isolated tree guide painting onto a dedicated `Paint` (`_guideLinePaint`)
    so resting/hover/active/glow shaders never bleed onto subsequent row
    borders, column dividers, or validation outlines.
  - Disposed transient per-frame `activeShader`/`glowShader` instances after
    paint, disposed `_cachedRestingShader` when `gradient` becomes `null`, and
    painted built-in guides in cell-local coordinates so resting gradient
    shaders stay cached across vertical and horizontal scroll frames.
  - Fixed dead first-hover glow animation by eagerly allocating `_guideGlow`
    (stopped while idle) when `highlight` is configured; moved guide controller
    lifecycle out of `build()` into `didChangeDependencies` / `didUpdateWidget`
    / `_rowsChanged`, paused ticks on `deactivate()` and when scrolled
    offscreen (`paintExtent == 0`), bounded initial `alwaysGlowWhen` scans, and
    replaced hash-based highlight change detection with field equality.
  - Unified tree indent resolution (`mzResolvedTreeIndent`) across disclosure
    leads, fit-column measurement, guide painting, and hit-testing; made
    `toggleTheme.guideColor` and `guideStrokeWidth` fallback symmetric so
    explicit `MzTableTree.guides` colors are never clobbered.
  - Prioritized disclosure chevron taps ahead of `onGuideTap`, added optional
    `connectsToPrevious`/`connectsToNext` on `MzTreeNode` and depth-0 `thread`
    hit-testing, cleared `_guideTapLevel` on `onTapCancel`/`detach()`,
    precomputed `hoverGuideSpan` once per hover change, supported variable-height
    `itemExtentBuilder` branch bounds, and aligned widget-cell toggle z-order
    with painted cells under `MzTreeGuidePaintOrder.aboveItems`.
* **120 FPS `MzAnimatedTableTheme` & null-safe `lerp`**:
  - Made `MzTableThemeDataTween.lerp` null-safe when `begin` or `end` is null
    and added `debugFillProperties` on `_MzAnimatedTableThemeState`.
  - Smoothly interpolated `rowDecoration`, `stripeDecoration`, `rowTextStyle`,
    and `MzTableRowThemeData.decoration` instead of midpoint snapping.
  - Narrowed `MzTableThemeData.equalsLayoutForRows` to layout-affecting fields
    and added paint-only cell text/toggle recoloring so `MzAnimatedTableTheme`
    color and light/dark transitions repaint at 120 FPS with zero row relayouts.

## 0.2.0

* **Native zero-widget tree & thread connector guides (`MzTableTree.guides`)**:
  - Depends on `mz_slivers: ^0.2.0` and re-exports `MzTreeGuides`,
    `MzTreeItemInfo`, `MzTreeGuideStyle`, `MzTreeGlowDirection`,
    `MzTreeGlowEffect`, `MzTreeGlowEffectBuilder`, `MzTreeGuideGlowPredicate`,
    `MzTreeGuidePaintOrder`, `MzTreeGuideHighlight`, `MzTreeGuideDetails`,
    `MzTreeGuidePainter`, `MzTreeGuideTapCallback`, and
    `MzTreeGuideHoverCallback` from `package:mz_table/mz_table.dart`.
  - Extended `MzTreeNode` backwards-compatibly with optional `isLastSibling`
    and `ancestorLines` (plus `toTreeItemInfo()` and `copyWith()`).
  - Paints guides directly inside `RenderMzTableRow` within the tree column's
    clipped `Rect` (zero cell wrappers, zero overhead when opted out,
    RTL-aware, respecting horizontal scrolling and leading/trailing pinned
    columns), with O(1) gutter pointer hit-testing (`onGuideTap`,
    `onGuideHover`), continuous multi-row `Gradient` shaders, paint-only
    `repaint` hook, and single-controller progressive path-traveling glow
    effects (`comet`, `trace`, `beam`, `pulse`, `effectBuilder`,
    `alwaysGlowWhen`) with zero widget rebuilds.
* **Guide & glow theming in `MzTableToggleThemeData`**:
  - Added `guides`, `guideColor`, `guideHoverColor`, `guideActiveColor`,
    `guideStrokeWidth`, and `guideHighlight` (with full `copyWith`, `merge`,
    `lerp`, and token derivation in `MzTableThemeData.fromTokens` while
    keeping `guides: null` by default for zero overhead when disabled).
* **`MzAnimatedTableTheme` & `MzTableThemeDataTween`**:
  - Added `ImplicitlyAnimatedWidget`-based `MzAnimatedTableTheme` and
    `MzTableThemeDataTween` using `MzTableThemeData.lerp` for smooth color,
    light/dark, density, border, and tree-guide/glow transitions in both
    Material and standalone non-Material apps.
* **Example gallery & benchmarks**:
  - Updated `TreeRowsPage` to showcase orthogonal solid/dashed + rounded
    elbows, clickable `rail`, custom `MzTreeGuidePainter`, continuous
    gradients, all `MzTreeGlowEffect` modes + `effectBuilder`, conditional
    `alwaysGlowWhen`, and `MzAnimatedTableTheme` transitions, plus `treeGuides`
    and `treeGuidesGlow` 120 FPS frame-gate scenes.

## 0.1.0

Initial pub.dev release of `mz_table`.

* **First-class table-scoped theming (`MzTableTheme` + `MzTableTokens`)**:
  unified `MzTableTheme` as the single theme widget carrying optional
  `MzTableThemeData.tokens` (`MzTableTokens`, `MzTableColors`,
  `MzTableTypography`, `MzTableRadii`, `MzTableDensity`, `MzTableMotion`,
  `MzTableIcons`, `MzTableIconRole`, `MzTableIconBuilder`), deriving defaults
  from `MzTableThemeData.tokens`, Material `ThemeExtension<MzTableTokens>`,
  ambient Material or Cupertino themes, or neutral light/dark fallbacks.
* **Standalone Material/Cupertino & hosted `mz_slivers`**: migrated all
  Material and Cupertino usage to the standalone `material_ui` (`^1.12.0`) and
  `cupertino_ui` (`^1.1.7`) packages (zero legacy Flutter Material or Cupertino
  SDK imports), dropped workspace-only `mz_core_flutter`,
  and depends on published `mz_slivers: ^0.1.1` (Flutter `>=3.47.0` / Dart
  `>=3.13.0`).
* **Enterprise QA & 100%-feature Playground hardening**: upgraded the gallery
  `PlaygroundPage` into a single-screen 100%-feature interactive matrix across
  all 4 theme skins (Material, Cupertino, Plain, Custom), and completed a
  17-pass adversarial QA loop (Playground, core library, all 87 gallery pages,
  and live Headless Chrome CanvasKit) culminating in back-to-back zero-P0/P1
  passes (Pass 16 & Pass 17 on the identical build). Fixes include: pure-widgets
  `MzPlainBooleanFilterBox` / `MzPlainSetFilterBox` with keyboard traversal and
  scroll/outside dismissal, Web `KeepAliveNotification` absorption in
  `MzCellTextEditor` (preserving active draft text across scroll-away/back),
  `CustomMultiChildLayout` scrollbar host with `shrinkWrap` edge/outside strip
  render boxes and mounted `notificationContext` / safe drag disposal, RTL
  single-line vertical caret guard in `MzTypedFilterBox` and direction-keyed
  `mzMaterialFilterBox` RTL hint alignment, pinned/trailing row-span clipping,
  and responsive small-phone (`360×640`) through `2.0x` text-scale gallery
  layouts.
* `MzTable` (a box that scrolls itself) and `MzSliverTable` (a sliver for
  a `CustomScrollView`) on one engine. Rows come from `.list`, `.builder`
  or an `MzTableDelegate` (row kinds, row keys); rows are built lazily and
  columns outside the viewport are left out.
* The table renders only: sorting, filtering, grouping and totals belong
  to the app's data layer (or collection_view's `CVTable`). The table
  shows the sort keys, filter inputs and groups it is given and reports
  what people do.
* Each feature is one optional settings object: `sorting`, `filtering`
  (filter row, column menu boxes, value checklist), `selection` (rows,
  cells, ranges, columns, checkbox column), `navigation` (row or cell
  cursor), `editing` (built-in editors, cell and row modes, validation,
  fill, undo and redo callbacks), `clipboard`, `columnResizing`,
  `columnReordering`, `pinning` (pinned rows and columns, per-row `MzRowPin`
  overrides via `MzTablePinning.rowPin`, pin budgets),
  `columnMenu`,
  `grouping`, `tree`, `rowDetails`, `rowReordering`, `rowSwiping`,
  `mergedCells`, `cellMarks`, `tooltips`, `placeholder` and
  `contextMenuBuilder`. Custom rows (`MzTableRowKind.custom`) cover app-owned
  banners, sub-headers, and pagination/load-more rows (data-layer `loadMore`
  row kinds are removed from the table).
* Header with column group bands, pinned leading and trailing columns and
  rows, footer and totals row, status bar, scrollbars.
* The columns are the app's: the table shows only `MzTable(columns:)`
  (widths, order, pins, `MzColumn.hidden`, `MzColumn.minimized`,
  `MzColumnGroup.expanded`), previews a drag while it goes on and reports
  each change as an event whose `applyTo` gives the new columns; an End
  the app does not apply puts the column back. A feature without its
  callback (`onResize`, `onReorder`, `onPinChanged`,
  `MzColumnHiding.onChanged`, `MzTableHeader.onFoldChanged`) shows no
  handle or entry. `MzColumnWidth.fit()` widths are solved by the table.
  `MzColumnPlan` replaces the old layout, sizer and auto-fit classes.
* `MzTableController` (optional) shares the columns as shown (read only),
  the cursor and the cell selection with `MzColumnPanel` and
  `MzTableGroupPanel` (both also take `columns:`).
* Rows of your own (group, custom and summary rows) paint in the table's
  columns with `MzTableRow.cells(plan: MzSliverTable.planOf(context))`, which paints
  text the way the cells do. A widget in a table that paints text of its
  own lays it out through the table's `MzTextCache`
  (`MzTextCache.maybeOf`, in `package:mz_table/extension.dart`).
* The timeline (Gantt) column is the package mz_timeline, on the table's
  public API: a foreground finds its rows with `MzTableForeground.maybeOf`
  and a cell its table's state with `MzSliverTable.maybePlanOf`,
  `horizontalPositionOf`, `focusModeOf` and `MzTableForeground.rowsStampOf`
  (the text cache and the foreground are in
  `package:mz_table/extension.dart`, a library under the main one as
  Flutter's `rendering.dart` is under `widgets.dart`); a controller
  subclass keeps screen state on rows through
  `MzTableController.didChangeRows`. `MzDefaultTableController` gives a
  controller a widget owns to the tables below it that are given none,
  as `DefaultTabController` does; the table shows it as its own (its
  drafts go as their rows and columns leave) and
  `MzSliverTable.maybeControllerOf` reads the controller a table shows.
* `MzAggregate` says that a column shows a total (sum, average, min, max
  or count); the reduction is the data layer's (mz_collection's
  `Aggregation`), so `MzAggregate.custom` is gone.
* Theming through `MzTableTheme` / `MzTableThemeData` over `MzTableTokens`,
  replaceable UI through `MzTableSlots`, Material defaults in
  `package:mz_table/material.dart`, and localization through
  `MzTableLocalizations`.
* **87-page interactive QA swarm hardening:**
  * Fixed horizontal scrollbar track-tap paging across `overlay`, `inside`,
    `outside`, and leading/trailing scroll areas; fixed `vInsideBody` gutter
    clearance, header/footer clamping, and opaque hit absorption; guarded
    Material scrollbar `trackVisibility` when `thumbVisibility: false`; painted
    `gutterDecoration` in `MzTableHorizontalScroll`.
  * Fixed non-text cell editor (`Choice`, `Date`, `Checkbox`) validation error
    popovers, `Enter` committing row edits on non-text cells, external
    Discard/Cancel buttons running before tap-outside commit, single-click
    checkbox toggle in `MzRowEditors.all`, and `MzDeferredEditor` unmount
    notifications + `Escape` exit.
  * Fixed `Escape` immediately dismissing column reorder drag feedback, drop
    indicators across hidden/collapsed column group edges, `MzHighlightDropIndicator`
    targeting the displaced slot, `MzColumnType.number` round-trip editing with
    custom `format`, header label vertical alignment projection (`y = 0`),
    `maxLines: 1` with `\n` ellipsis/overflow tooltips, pinned-row `spanRows`
    boundaries, `MzResizeBehavior.chain` single-tap restore on minimized strips,
    `Ctrl/Cmd+click` and `Shift+click` column header selection, paged
    `MzSelectAllScope.loaded` header checkbox state, lower-half fill handle
    hit-testing, filter dialog `Localizations.override` propagation, date range
    filter box display/clearing, modal filter rollback & empty-search guard,
    `MzColumnMenu` slot gating, `MzColumnPanel` pin/autofocus/last-column guards,
    vertical-scroll & `Directionality`-flip swipe strip closing, `Escape`
    exiting `MzRowDetails`, and disabled context-menu dimming on macOS/Web.
* **Pre-release enterprise interaction & rendering polish:**
  * Unified O(visible) vertical row-span rendering (`MzRowSpanAlignment.sticky`,
    `.center`, `.top` via `MzTableCellThemeData.rowSpanAlignment`), pinning
    merged labels under headers while scrolling and centering across merged
    runs.
  * Customizable column reordering matching `MzRowReordering`: `sourceMode`
    (`MzDragSourceMode.ghost` default, `.hidden`, `.original`),
    `displaceColumns`, `dropIndicator` (`MzDropIndicator`), `feedbackBuilder`
    (`MzColumnDragDetails`), `animationStyle`, and full-column drag feedback.
  * Live dashed fill-handle drag preview across target cells before release
    (with Escape cancelling only the fill drag while preserving selection).
  * Scoped web `BrowserContextMenu` suppression strictly to when the pointer is
    inside a table with a custom context menu.
  * Column resize handles automatically yield to vertical and horizontal
    scrollbars; `MzTableHorizontalScroll` wheel signals now honor ancestor
    scroll physics; directional `leadingWhenScrolledPast` /
    `trailingWhenScrolledPast` clipping against opposite pinned regions;
    nested collapsible `MzColumnGroup` collapse; and snappier `200 ms`
    default `MzCellTooltips.waitDuration` (2.5× faster than `500 ms` while
    preventing pointer-sweep flicker and preserving 0-build hover cost).
* Interactive cross-feature polish: trailing-pin resize line clipping,
  `autoHeight` header/band resize metrics, filter-row & `MzRowEditors.all`
  resize yields, merged-cell auto-fit skipping, header menu-button resize
  clearance, `afterLabel` filter-icon placement, narrow filter-input clipping,
  `MzFilterRow` pin-budget order, band-header hover/tooltip guard, risen
  `spanned` header rects, scrolled-off tooltip hiding, multi-column reorder
  slide stability, `mzDropAt` pinned-column stability, `WhenScrolledPast`
  auto-scroll drag delta, single-padded widget headers & full-size drag
  ghosts, merged-cell drag-selection & column-selection edges, header
  fill-handle guard, `spanRows` & `pinTheme.fill` row-state tints,
  editor tap-outside commit on non-data rows, covered-column row-focus edit
  skip, staged `editing.pending` `spanRows` updates, vertically centered
  Material inline editors, `MzColumnStyle.decoration` hover resolution, and an
  all-features **Feature playground** gallery page.
* Performance, reliability, and dual-SDK polish: `_MzFilterCellElement` subtree
  caching, 3-slot column window memoization, `preMountCells()` /
  `needsCellUpdate` / lockstep cell pairing, lazy `MzTableController`
  `range`/`draft`/`_filterDrafts` (`bare/js` `-2.4%`, `bare/wasm` `-0.4%`),
  open-bottom group card clipping (`MzGroupDecoration.sectionFor(openBottom:)`),
  page-global web `BrowserContextMenu` refcounting across sibling and nested
  tables, State-owned `marksListenable` preventing disposed `MzCellCursor`
  access on `controller: null -> external` swaps, Flutter `3.47.0` / Dart
  `3.13.0` compatibility (`_MzStateOp` `WidgetStatesConstraint` operators,
  detachable `_MzTextInputClient` proxy for `TextInput._lastConnection`,
  paint-only scroll child semantics transform delta in `MzRowSemantics`,
  non-`GlobalKey` `_requestKeyboard`, and private named initializing formals),
  `99.72%` combined VM + Chrome line coverage, calibrated heap soak PASS, and
  Chrome + Firefox 153.0 QA PASS.

### Moving from the 1.x table

The 1.x table (`package:mz_table/legacy.dart`, `cell_row.dart` and the
generic `MzTable<T>`) is deleted; `package:mz_table/mz_table.dart` is the
table above. Every type that kept its name (`MzTable`, `MzColumn`,
`MzTableController`, `MzColumnWidth`, ...) loses its row type parameter:
a column reads its row by index (`text: (row) => items[row].name`). The
names that went, and what to use instead:

| 1.x name | Use instead |
|---|---|
| `MzCell`, `MzColumnSpan` | `MzTableVicinity` (a cell's row and column); `MzTableRow.cells(columnSpan:)` |
| `MzCellCallback`, `MzRowCallback`, `MzCellHoverCallback` | `MzTableGestures` (`onRowTap` with `MzRowTapDetails`, the hovered cell) |
| `MzCellFocus`, `MzCellFocusCallback`, `MzRowFocusCallback`, `MzCursorEvent`, `MzCellCursorRows` | `MzCellCursor` (an `MzCellPosition`) and `MzTableNavigation.onCursorChanged` (`MzCursorChange`) |
| `MzMovePastEnd` | `MzCursorPastEnd` |
| `MzPasteEvent`, `MzCutEvent`, `MzClearEvent`, `MzTableFill` | `MzCellPaste`, `MzCellCut`, `MzCellClear`, `MzCellFill` |
| `mzToTsv`, `mzParseTsv` | `MzTableClipboard` (the table reads and writes the clipboard's TSV itself) |
| `MzCellSelection`, `MzTableGroupSelection` | `MzTableSelection.cells(range:)` with `MzCellRange` / `MzCellRangeController`; `MzTableGroup.selected` |
| `MzTableListDelegate` | `MzTable.builder` / `MzTableBuilderDelegate` |
| `MzTableRowChange`, `MzTableRowChanges`, `MzTableRowsInserted`, `MzTableRowsRemoved` | a new `dataVersion` (rows are read by index; keys follow `rowKey`) |
| `MzTableRowExtentBuilder` | `MzTableItemExtentBuilder` (`itemExtentBuilder:`) |
| `MzTableColumns`, `MzColumns`, `MzColumnLayoutScope`, `MzCellRowSync` | `MzColumnPlan` (`MzSliverTable.planOf`) and `MzColumnSolution` |
| `MzTableRowCells`, `MzSectionDecoration` | `MzTableRow.cells`; `MzGroupDecoration` |
| `MzTableEditorBuilder`, `MzCellTextFieldBuilder`, `MzCellTextFieldDetails` | `MzCellEditorBuilder` (`(context, cell, draft)`), `MzCellEditorBoxBuilder`, `MzCellEditorBoxDetails` |
| `MzTableEditScope` | `MzEditDraft` (the open editor's draft, `MzTableController.draft`) |
| `MzPaintedCell` | `MzColumn(text:, paint:)` and `MzCellPaints` |
| `MzCellOutline` | `MzCellStyle` (its border) |
| `MzCellSemanticsResolver` | `MzColumn(semanticsText:)`, `MzCellSemantics` |
| `MzColumnChooserDetails`, `MzShowColumnChooser`, `showMzColumnChooser` | `MzColumnPanelDetails`, `MzShowSideSheet`, `showMzColumnPanel` |
| `MzShowColumnMenu`, `MzContextMenuDetails`, `MzContextMenuWidgetBuilder` | `MzColumnMenu` (`MzColumnMenuBuilder`); `MzTableContextMenu`, `MzTableContextMenuBuilder` |
| `MzRowAnchor`, `MzRowAnchorCallback` | `contextMenuBuilder:` (`MzTableContextMenuDetails.anchor`) |
| `MzShowChoicePicker` | `MzChoicePickerBuilder` (`MzTableSlots`) |
| `MzFilterInputBuilder`, `MzMaterialFilterField` | `MzColumnFilterFieldBuilder`, `MzColumnFilterField` |
| `MzHeaderCellWrapper`, `MzSortIconBuilder`, `MzHeaderTooltipBuilder` | `MzHeaderPartsBuilder` (`MzHeaderCellParts`), `MzHeaderCellBuilder`, `MzTooltipBuilder` |
| `MzColumnDragThemeData` | `MzColumnResizeThemeData` and the drop indicators (`MzDropIndicator`) |
| `MzPinShadowPainter` | `MzPinShadow` (`MzTablePinThemeData.shadow`) |
| `MzScrollbarLook` | `MzScrollbarBuilder` (`MzScrollbarDetails`, `MzScrollbarStyle`) |
| `MzSwipeActionItem`, `MzSwipeActionsStrip` | `MzSwipeAction`, `MzSwipeActionsBuilder` (`MzSwipeActionsDetails`) |
| `MzSliverItemReuse` | none: the table keeps no row reuse pool (`MzTablePerformance` keeps `pacing`) |
| `cell_row.dart`: `MzCellRow` and its parts (`MzCellRowCells`, `MzCellRowMarks`, `MzCellRowScroll`, `MzCellRowSemantics`, `MzCellRowStyle`, `MzCellGestureFactories`, `MzCellHintResolver`, `MzRowCellHintResolver`, `MzRowLabelResolver`, `MzCellPredicate`, `MzRowLook`), `MzTableFooterRow`, `MzGroupSpans`, `MzRowSpan`, `MzRowSpanOverlay` | `MzTableRow.cells`, `MzTableFooter`, `MzMergedCells` and `MzColumn(spanRowsWhen:)` |
| `cell_row.dart`: `MzColumnDragHandle`, `MzColumnResizeHandle`, `MzColumnResizeProxy`, `MzColumnReorderProxy`, `MzColumnReorderController`, `MzColumnDropIndicator`, `MzColumnDropIndicatorAlignment`, `MzResizableCell`, `MzCellAnimatedOffsets` | `MzColumnResizing`, `MzColumnReordering` (`MzColumnResizeEvent`, `MzColumnReorderEvent`, `applyTo`) |
| `cell_row.dart`: `MzTableHorizontalScrollbar` | `MzTableScrollbars`, `MzTableHorizontalScroll` |
| `cell_row.dart`: `MzTextCache`, `MzCachedParagraph`; `MzText`, `RenderMzText` | none: the table's text cache is internal (its size is an engine constant; text is drawn as `dart:ui` paragraphs, as `Text` draws it); one line of text outside a table is a `Text` |

### Behaviour notes

* An editable table needs row keys (`rowKey`, or a delegate's
  `MzTableDelegate.rowKey`): it asserts that every data row has one, in
  every edit mode, as `ReorderableListView` asserts its children's keys.
  Without keys (a table that does not edit) the focus, the pending values,
  the errors and the selection go by index, as `ListView` keeps an unkeyed
  child's state.
* An edit whose column is hidden, minimized, collapsed in its group, made
  zero wide or replaced writes its text and ends as `editorGone`
  (`onEditEnded`); a minimized or zero-wide cell does not edit.
* A cell range over merged cells takes the whole merged cell.
* Accessibility: a cell tooltip shows on keyboard focus and on a long
  press, and Escape dismisses it; timeline bar keys work in every
  navigation mode, with Alt+Ctrl (Alt+Meta) arrows to move a bar's start
  and Alt+J to scroll to the bar; every number the default strings say
  goes through `formatCount`; the selected row's bar, a checked box, a
  range's outline and the fill handle keep 3:1 against every row fill.
* `MzTimelineLocalizations` has `startBarEarlier`, `startBarLater`,
  `showBar` and `formatCount`; `MzTimelineEditing.hoverCardWaitDuration`
  (350 ms by default) is the wait before a bar's hover card.
* `MzScrollbarSpan.table` draws the look's `RawScrollbar` over a scroll as
  wide as the table.
* A table's settings are read where they are used, never written into the
  controller as the table builds: the column layout reads the table's
  columns and `MzTablePinning` settings, a timeline takes its column's
  settings with the column. The controller holds no column or pin
  settings of its own. `MzColumnPanel(columns:)` and
  `MzTableGroupPanel(columns:)` show the columns they are given.
* A column's `MzColumnWidth.resizable` width and bounds are the column's
  values; a resize's End gives the new width to apply.
* The selected rows are the app's data only: the table reads the
  `MzSelectedRows` it is given as it builds and asks for changes through
  `MzTableSelection.onChanged` (`MzRowSelectionChange`: added and removed
  keys, `only`, or `allExcept`; select all is one event the app applies,
  with no row read, in both `MzSelectAllScope`s: the change names its
  `scope`, and the app resolves "the rows it has" or "every row"). The cell range is screen state in
  `MzCellRangeController` (`MzTableController.selection`), by row index
  and column id, clamped to the rows on read and kept at its address
  when the rows change.
* Nothing is written or told while the table builds. A row edit whose
  editor goes while its row stays (a column hidden or replaced) keeps its
  values pending, as batch mode does, and ends as `editorGone`; an
  app's plain `ValueNotifier` given as `focusedRow` is written only when
  the focus moves on (an `MzFocusedRow` reads the row handed on);
  `MzTableNavigation.onCursorChanged` reports moves people and code make,
  not the table's own placement as it builds.
* Each look has one place:
  * a cell's text style and alignment are its column's
    `cellStyle: MzCellStyle(textStyle:, alignment:)` (`MzCellStyle.from`
    takes a plain `TextStyle`); `MzColumn.textAlignment` reads the cell
    style's alignment, else the type's, else `numeric`'s;
  * a header cell's are `headerStyle: MzCellStyle(textStyle:, alignment:,
    padding:)`: its text style resolves with the header cell's hover and
    focus over `MzTableHeaderCellThemeData.labelStyle`, its padding pads
    the cell in place of `labelPadding`, and `MzColumn.headerAlignment`
    reads it;
  * `MzColumn.rowNumber` is `numeric` (end-aligned) and takes `cellStyle`
    and `headerStyle`;
  * in `MzTableThemeData`, `dataRowHeight` is the data rows' height
    (`rowHeight` reads it); `rowDecoration` resolved with no state is
    their base decoration (under a stripe or a row style's), its states
    paint over it and a state that resolves to the base paints nothing;
    `rowTextStyle` (no state) is the text style the table measures data
    cells in; `cellStyle` is their cell style. The header, footer and
    group rows take their own themes.
* Architecture consolidation, bug fixes, and hot-path performance (0 public
  API changes):
  * Consolidated `lib/src/` from 139 to 105 files (-24.5%, 36,079 → 35,748
    code lines across all 14 bucket gates), trimming release gallery bundle
    size by 3.0% JS / 3.1% WASM gzipped (`bundle_size.py` PASS).
  * Collapsed `MzTableRowShape` into one `RenderObjectWidget` with lazy
    `KeepAliveHandle`, lazy swipe handling, and lazy `ClipRectLayer`; made
    `MzTableMenuAnchor`'s animation controller lazy on first open; added
    memoized `MzColumnSolution.windowAt` with O(P) single-pass pinned starts,
    16-entry MRU paragraph style cache in `MzTextCache`, fast unpinned row
    paint path, zero-allocation header metrics in `MzTable`, and direct
    gutter/pin-edge painting in `_RenderMzStrip`.
  * Fixed `_ownFocusNode` disposal leak in `MzSliverTable._updateFocusNode`
    (with GC regression test), added missing semantics label on
    `MzCellDateEditor`, and fixed scrollbar strip drag-preview rebuild and
    pinned-edge repaint.
  * Verified across 5,088 unit/widget/hygiene/mirror/leak tests, 13/13
    goldens, `mz_timeline` (12/12 Chrome 120 FPS PASS), and all 276 Chrome
    release runs (JS & WASM, headless & headed GPU, 1k/10k/1M rows: WASM
    headless p95 1.72–4.78 ms with 0 frames over 8.33 ms; JS headless p95
    1.36–6.77 ms, -14% to -51% faster on resize/drag/diagonal/filterTyping/
    widgetTextSideways; 23/23 O(1) 1M-vs-10k scaling PASS).
* Hardened across 13 independent blind-QA rounds (**112 confirmed bugs fixed**
  with regression tests, 5,211 passing tests, 0 failures, 0 leaks,
  `lib_hygiene_test` and `lib_mirror_test` PASS), covering re-entrant edit and
  callback delegate shrink safety, silent build-time cursor/draft/filter sync,
  `LayoutBuilder`/viewport widget cell measurement, nested-table isolation,
  sticky/pinned/RTL geometry, clipboard/fill/selection/filter edge cases, and
  zero-layout selection painting. Re-verified with full release gate (22/22
  PASS) and Chrome 120 FPS JS headed GPU (`scroll` 2.91 ms, `sideways` 3.04 ms,
  `grouped` 3.29 ms, `diagonal` 4.96 ms, `editSideways` 3.18 ms — all 0 frames
  over 8.33 ms; `heavySideways` 7.06 ms, beating Flutter twin 7.62 ms).
* Full 88-page Chrome visual audit (`86` `mz_table` gallery pages + `2`
  `mz_timeline` pages, 1440×900, 0 console/runtime errors) and engine fixes
  with regression tests and updated golden baselines:
  * Fixed column-aligned custom `MzTableRow.cells` rows inside decorated
    groups (`MzGroupDecoration.card` / `gutter`) shifting sideways by
    `paint.inset` and overflowing right (`MzRowDecorationInset` passes inset
    and corner radius to `RenderMzTableRow` without offsetting column
    geometry, while non-`MzTableRow` custom widgets keep outer padding).
  * Fixed `trailingWhenScrolledPast` / `leadingWhenScrolledPast` occlusion so
    plain body columns clip cleanly behind stuck scrolled-past columns.
  * Fixed default group row labels inheriting `numeric: true` end-alignment
    on column 0; group labels now stay start-aligned beside their toggle.
  * Fixed wide column-group band headers centering labels/toggles off-screen
    when partially clipped by the viewport; band cells now center within
    their visible region intersection.
  * Defaulted `MzTableHeaderCellThemeData.alignsWithCells` to `true` so
    right-aligned columns align their headers with their cells out of the
    box.
  * Extended `MzTablePinThemeData.fill` to group, footer, custom, and
    placeholder rows (keeping header rows unfilled).
  * Added `MzTableSlots.filterInputBuilder` (wired by `MzMaterialTableTheme`
    to `MzMaterialTableSlots.filterInput`) so set-checklist and boolean
    filter cells render out of the box, kept typed filter hints single-line
    (`hintMaxLines: 1`), and fixed RTL hint alignment + LTR bidi ordering.
  * Highlighted active pin/group icons in `MzColumnPanel` with
    `colorScheme.primary`, dimmed disabled `MzTablePager` navigation buttons,
    and added `MzRowReordering.showHandleColumn` (`true` by default) to
    suppress the auto-injected handle column when a custom handle column is
    used.
  * Verified across 5,221 `mz_table` tests (including updated goldens), 347
    `mz_table/example` tests, 293 `mz_timeline` tests, and 32
    `mz_timeline/example` tests (all PASS, 0 leaks) plus visual Chrome
    re-verification of all affected screens.
  * Updated pinned group rows to rely on `mz_slivers`'s full pinned-band row
    clipping instead of forcing a hardcoded opaque `surface` fill when
    `MzTableThemeData.color` is null, eliminating scrolled-row bleed behind
    transparent or custom `groupRowBuilder` rows while keeping
    `MzGroupDecoration.gutter` (`includeGroupRow: true`) visible behind pinned
    group rows.
  * Added `MzGroupDecoration.followsPin` (`false` by default, on constructor
    and `.card`/`.rail`/`.gutter`) forwarded to `MzSectionDecoration.followsPin`.
  * Added `MzScrollbarPlacement` (`overlay`, `inside`, `outside`) and
    symmetric scrollbar configuration on `MzTableScrollbars`:
    `horizontalPlacement` (default `overlay`), `verticalPlacement` (default
    `overlay`), `verticalSpan` (`MzScrollbarSpan.table` default or `.body`
    aligned immediately before trailing pinned columns),
    `horizontalBeforeFooter` (`true` by default), and
    `verticalClearsPinnedRows` (`true` by default, clearing both pinned headers
    and pinned footers), `gutterSpacing` (gap between the table border and
    `outside` strips, collapsing when not overflowing), and `gutterDecoration`
    (custom `Decoration` for `inside`/`outside` strips, overriding
    `gutterColor`). Inside horizontal strips now also paint a crisp top
    separator border when `gutterLines` is enabled.
  * Fixed column group header bands shrinking, wrapping, and truncating their
    content when scrolled horizontally: normal-width band cells now always keep
    their full spanned column width (and avoid per-frame relayout during
    sideways scroll), groups wider than their viewport region pin to a constant
    region-wide slice without ever shrinking as they scroll off-screen, and
    fixed-height band labels (both painted and collapsible) stay single-line
    with horizontal padding and ellipsis.
  * Fixed column resizing over merged column group headers (both
    `MzBandLayout.levels` and `MzBandLayout.spanned`), horizontally merged body
    cells (`MzMergedCells.columnSpan` / `MzTableRow.cells(columnSpan:)`),
    spanning group/footer labels, full-width custom rows, and open detail
    panels: interior merged whitespace no longer triggers resize cursors or
    drags, and hover/drag resize indicator lines skip across merged cells and
    merged header bands while keeping start and end edges resizable.
  * Resolved 39 cross-feature interaction bugs from deep interactive QA across
    RTL (painted toggle/icon mirroring, collapsed body strip chevron, wide
    `autoHeight` multiline band centering, RTL menu placement), keyboard &
    editing (`_groupMove` & `leaveDetail` merged-cell navigation, header
    horizontal reveal in grouped/empty tables, `focusAfterRows` & group-row
    `onCursorPastEnd`, `MzEditMode.row` Enter+Tab and read-only click commits,
    group-row tap commits, validation focus retention & non-text editor error
    frames/outside-tap commits, filter-row reveal, menu-focused shortcut
    guards), clipboard & selection (merged-cell & `pending`-aware copy/paste,
    grouped-table `Ctrl+A` paste, `range: false` / `single` mode guards), and
    drag/lifecycle (fill-handle hide during edit & `Escape` cancel, desktop row
    drag & detail-panel long-press guards, group/footer keyboard row reorder,
    collapsed-group-safe & `MzPinBudget`-aware column reorder, `Escape` cancel
    & `PointerCancel` hold guard, `spanRows` + `autoHeight`/detail breaks,
    stale hover cleanup on row shrink, live mid-resize width updates,
    `MzTipSlot` strip updates, and live `autoHeight`/pin-budget scrollbar
    insets).
  * Enterprise hardening, API/SDK-idiom audit, web DOM leak fix, 120 FPS /
    heap-soak verification & bundled AI skills (2026-12-04):
    - **Reliability, SDK idioms & memory leaks (P0/P1/P2 across all 20
      `lib/src/` folders + all 13 live Chrome defects):** fixed web semantics
      DOM `<input>` focus & typing in `MzCellTextEditor` and
      `MzTypedFilterBox`; fixed `flt-text-editing-host` Flutter Web DOM form
      leak by setting `autofillHints: null` on all 4 built-in text inputs
      (`MzCellTextEditor`, `MzTypedFilterBox`, and both `MzMaterialFilterDialog`
      fields); fixed locked-column hover/drag label duplication, off-screen
      custom editor reveal, tight-viewport (`1440×360`) scrollbar/header
      overlap, RTL 2× ellipsize leading clip, mobile `390×844` swipe-actions
      preset, and rapid wheel/touch scroll under active semantics; fixed
      `directData` `restyleCells` updates, safe `isRepaintBoundary` toggling in
      `_RenderMzCellSemantics`, lazy `FocusNode` & `_textMode` focus guard in
      `mz_cell_editors.dart`, physics-change detection, non-short-circuited
      live scrollbar metrics, `_epoch` re-entrancy guard in
      `MzEdgeAutoScroller`, `dataVersion` expanded-detail extent encoding,
      `MzTextCache` non-start-aligned key thrashing, `MzColumn.drivesRowHeight`,
      unmodifiable `MzRangeSelect` & `displayLeaves` snapshots, `picked` draft
      commits, symmetric `_syncSemanticsListener`, `RenderMzTipSlot.cell`
      dirty check, `MzTableMenuAnchor` reopen-safe `_menuAt` cleanup,
      `MzRowDecorationInset` dependency registration, `backgroundBlendMode`
      guard, and localized checkbox/group-chip semantics.
    - **Code size, web bundle tree-shaking & public API hygiene:** ratcheted
      `lib/` code size downward across every bucket (`38,948 → 38,713` code
      lines, **-235** net; all 14 `lib_size_test` gates `<=` baseline); restored
      bare web tree-shaking for unused optional features (`-41.4 KB` gz bare JS
      win; `tool/performance/bundle_size.py --package mz_table` **PASS**:
      `bare/js` `630,839 B` gz `-2.1%`, `bare/wasm` `588,157 B` gz `+1.9%`,
      `full/js` `1,520,327 B` gz `+0.1%`, `full/wasm` `1,692,580 B` gz `+0.1%`);
      deleted dead `@internal MzCellLook` and hoisted per-row/per-build
      allocations (`plan.leavesById`, `MzTableThemeCache`, `cellGeometry`,
      `RegExp`s, shortcuts map); synced `public-api-mz_table.txt` with 3 clean
      additive members (`MzMountPacing.copyWith`, `MzSliverPinning.copyWith`,
      `MzCachedParagraph.boxed`, **0 removals**); added `repository`,
      `issue_tracker`, and `topics` to `pubspec.yaml`.
    - **Coverage, tests & goldens:** **99.07%** line coverage across
      `packages/mz_table/lib/` (`20,194 / 20,384` lines; **61/102** files at
      `100.00%`, 6 entire folders at `100.00%`); consolidated test files (`147`
      core + `33` example); **5,506** `mz_table` core tests (including **18/18**
      zero-skip macOS visual goldens — +5 new state goldens) + **356** example +
      **293** `mz_timeline` tests — **6,155 passed, 0 failed, 0 skipped, 0
      leaks**.
    - **Chrome 120 FPS, calibrated heap soak & live Chrome QA:** live desktop
      (`1440×900`, `1440×360`, `600×700`, Dark + RTL + 2×) + mobile touch
      (`390×844 @2x`, real CDP touch swipe) Chrome QA **13/13 defects fixed, 0
      console/build warnings**; headed Metal GPU steady-state **32/32 PASS @
      10k & 1M** WASM (p95 `2.43–5.47 ms`) and **32/32 PASS @ 10k / 31/32 PASS
      @ 1M** JS with **32/32 O(1) 1M-vs-10k scaling PASS** (all 8 new stress
      scenes + `scroll@heavy` **9/9 PASS @ 1M**); calibrated Chrome heap soak
      **PASS** (`--warmup-cycles 100 --soak-cycles 100`: **0/11** surviving
      weak probes, `flt-text-editing-host` **0** forms/inputs, flat
      `embedderHeapUsedSize` & `backingStorageSize`, V8 snapshot Dart/JS
      objects net negative `-3,272 B`).
    - **Bundled AI skills (Dart `skills` CLI 1.0):** upgraded to 2
      progressive-disclosure skills (`mz-table-tables` +
      `mz-table-customization`, 8 zero-lint Markdown files) covering **312 /
      312 (100%)** public exports across `mz_table.dart`, `material.dart`, and
      `extension.dart` with **16 / 16** strict-analyzed Dart snippets;
      `tool/verify_package_skills.py --package mz_table` **PASS** (identical
      install, strict analyze, and consumer tests).
