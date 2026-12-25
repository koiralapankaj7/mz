# Features & Interaction

Every feature in `mz_table` is an opt-in settings parameter on `MzTable` /
`MzSliverTable`. Leaving a parameter `null` disables it at zero runtime cost
(one exception: `navigation` auto-defaults to `const MzTableNavigation.cells()`
when `selection != null || editing != null`). The table never mutates your data
— it renders the state you pass and reports user actions via callbacks.

## 1. Sorting (`MzTableSorting`)

- Pass `sorting: MzTableSorting(sortKeys:, onSort:, multiSort: true, triState: true, canSort:)`.
- `sortKeys: List<MzSortKey>` holds `MzSortKey(columnId, MzSortOrder.ascending)`
  (or `.descending`).
- `onSort: (MzSortChange change)` delivers `change.columnId`, `change.order`,
  `change.keys` (the computed next sort list), and `change.additive`.
- Control sort icon placement via `MzColumn.sortIconPosition` or
  `MzTableHeaderCellThemeData.sortIconPosition` (`MzSortIconPosition.afterLabel`,
  `.start`, `.end`).

## 2. Filtering (`MzTableFiltering` & `MzValueChecklist`)

- Pass `filtering: MzTableFiltering(inputs:, onChanged:, filterRow: true, invalid:, inputFor:, valuesFor:, countsFor:, inputBuilder:, height:)`.
- `inputs: Map<Object, MzColumnFilterInput>` stores each column's active filter
  (`text`, `values`, `min`, `max`, `isEmpty`).
- `onChanged: (MzFilterChange change)` reports updates; call
  `change.applyTo(inputs)` to produce the updated map.
- `MzFilterInputKind` (`text`, `number`, `date`, `boolean`, `set`, `none`) is
  inferred from `MzColumn.type` / `MzColumn.filterKind` or overridden via
  `inputFor:`.
- Supply `valuesFor:` and `countsFor:` to power the column menu's
  `MzValueChecklist(maxValues: 1000)` (`MzValueChecklistEntry`,
  `MzColumnFilterDetails`) and set filter inputs (`MzColumnFilterField`,
  `MzColumnFilterFieldBuilder`).

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

typedef Product = ({int id, String name, String category, double price});

class FilterableProductsTable extends StatefulWidget {
  const FilterableProductsTable({required this.products, super.key});

  final List<Product> products;

  @override
  State<FilterableProductsTable> createState() =>
      _FilterableProductsTableState();
}

class _FilterableProductsTableState extends State<FilterableProductsTable> {
  Map<Object, MzColumnFilterInput> _inputs = const {};

  List<Product> get _filtered => widget.products.where((p) {
    final nameQuery = _inputs['name']?.text?.trim().toLowerCase() ?? '';
    if (nameQuery.isNotEmpty && !p.name.toLowerCase().contains(nameQuery)) {
      return false;
    }
    final categories = _inputs['category']?.values;
    if (categories != null && !categories.contains(p.category)) {
      return false;
    }
    return true;
  }).toList();

  @override
  Widget build(BuildContext context) {
    final rows = _filtered;
    final categories = widget.products.map((p) => p.category).toSet().toList();
    return MzTable.builder(
      rowCount: rows.length,
      rowKey: (i) => rows[i].id,
      dataVersion: _inputs,
      columns: [
        MzColumn(id: 'name', title: 'Name', text: (i) => rows[i].name),
        MzColumn(
          id: 'category',
          title: 'Category',
          filterKind: MzFilterInputKind.set,
          value: (i) => rows[i].category,
          text: (i) => rows[i].category,
        ),
        MzColumn(
          id: 'price',
          title: 'Price',
          numeric: true,
          type: MzColumnType.number(value: (i) => rows[i].price, decimals: 2),
        ),
      ],
      filtering: MzTableFiltering(
        inputs: _inputs,
        valuesFor: (col) => col.id == 'category' ? categories : null,
        onChanged: (change) =>
            setState(() => _inputs = change.applyTo(_inputs)),
      ),
      columnMenu: const MzColumnMenu(
        filterDialog: true,
        checklist: MzValueChecklist(),
      ),
    );
  }
}
```

## 3. Selection & Ranges (`MzTableSelection`, `MzCheckboxColumn`, `MzCellRangeController`)

- **Row selection**: `MzTableSelection.rows(selected:, onChanged:, checkboxColumn:, mode:, selectOnTap:, selectAll:, checkboxShiftRange:, selectableRowCount:, cells:)`.
  - `selected` is an `MzSelectedRows` (`MzSelectedRows.none`,
    `MzSelectedRows({keys})`, or `MzSelectedRows.allExcept({excluded})`).
  - Apply `MzRowSelectionChange` with `change.applyTo(selected)`.
  - Requires `rowKey` on the delegate/builder.
  - `mode:` (`MzSelectionMode.multiple`, `.single`, `.none`), `selectOnTap:`
    (`MzRowClickSelect.desktop`, `.replace`, `.toggle`, or `null` for checkbox
    only), `selectAll:` (`MzSelectAllScope.loaded` adds the keys of the enabled
    rows, those of closed groups and branches included where the delegate names
    them in `hiddenRowKeys`; `.all` asks for every row of the source).
  - `checkboxColumn: MzCheckboxColumn(id: 'select', width:, pin:, index: 0, title:, style: MzCheckboxStyle(...), selectAll: true)`
    prepends a pinned selection checkbox column.
- **Cell & column selection**: `MzTableSelection.cells(range: true, columns: false, mode:, onRangeChanged:)`
  or `MzTableSelection.columns(mode:, onRangeChanged:)`.
  - `MzCellRange(anchorRow, anchorColumn, focusRow, focusColumn)`,
    `MzCellRange.cell(row, column)` and `MzCellRange.column(id)` (`isColumn`)
    represent rectangular ranges.
  - `MzTableController.range` (`MzCellRangeController`) holds them all in one
    list: `ranges`, `range` (the active, last one), `startRange`,
    `extendRange`, `setRange`, `setRanges`, `remove`, `clear`.
  - Copy, cut, clear, paste and fill take the ranges; without one, the selected
    rows; without those, the focused cell. A column without
    `MzColumnAction.select` and a disabled row are never taken.
  - With row keys the ranges move with their rows; one between whose ends the
    rows or their order changed is left with its anchor cell.
  - `onRangeChanged: (MzCellRangeChange)` reports `ranges`, `widened`,
    `columns`, `cause`.

## 4. Navigation, Cursor & Keyboard Intents (`MzTableNavigation`)

- `MzTableNavigation.cells(focusMode: MzCellFocusMode.cell, focusOnEntry:, revealFocusedCells: true, handsFocusOn: true, header: true, canActivate:, nextFocusableRow:, onCursorChanged:, onCursorPastEnd:, onCellActivate:, shortcuts:, actions:)`
- `MzTableNavigation.rows(...)` sets `MzCellFocusMode.row` (`MzCellFocusMode.none`
  disables cell focus).
- `canActivate` is asked for each cell a key passes. With long runs of rows it
  refuses, `nextFocusableRow: (row, {required forward}) => int?` names the next
  row the focus may rest on, so a key passes the run in one call.
- `MzTableController.cursor` (`MzCellCursor`) holds `MzCellPosition`
  (`row`, `rowKey`, `column`, `active`, `byKeyboard`, `isHeader`, `headerLevel`;
  or `MzCellPosition.header(...)`). Selected cells go with it: every move of the
  user selects the cell the cursor goes to, also Tab and Enter out of an editor;
  code that puts it on a cell outside the selection selects that cell
  (unreported), on one inside leaves the selection.
- Callbacks: `onCursorChanged(MzCursorChange)`, `onCursorPastEnd(MzCursorPastEnd)`,
  `onCellActivate(MzCellActivate)`.
- Default shortcuts come from `MzTable.defaultShortcuts` /
  `MzTable.defaultShortcutsFor(platform)` and dispatch `MzTableIntent` subclasses:
  - Movement (`MzTableMove` enum: `up`, `down`, `left`, `right`, `nextCell`,
    `previousCell`, `rowStart`, `rowEnd`, `leftEdge`, `rightEdge`, `firstRow`,
    `lastRow`, `tableStart`, `tableEnd`, `pageUp`, `pageDown`):
    `MzMoveIntent`, `MzMoveIntent.extendingRange`, `MzExtendRangeIntent`,
    `MzLeaveTableIntent`.
  - Activation & selection: `MzActivateIntent`, `MzCancelIntent`,
    `MzSelectAllIntent`, `MzSelectColumnIntent`, `MzColumnIntent`,
    `MzToggleRowIntent`, `MzToggleGroupIntent`, `MzContextMenuIntent`.
  - Editing & fill: `MzEditCellIntent`, `MzEditChangedIntent`,
    `MzCommitEditIntent`, `MzCancelEditIntent`, `MzUndoIntent`, `MzRedoIntent`,
    `MzFillDownIntent`, `MzFillRowIntent`.
  - Clipboard: `MzCopyIntent`, `MzCutIntent`, `MzPasteIntent`, `MzClearIntent`.
  - Column & row manipulation: `MzMoveColumnIntent`, `MzResizeColumnIntent`,
    `MzMoveRowIntent`.
- `Escape` closes one thing per press, the nearest first: a drag, a menu that a
  cell opened, the edit, then what is open beside the table, then the selected
  ranges. In a control of a cell it gives the keyboard back to the table first.
  Its repeats while it is held do nothing. For the thing beside the table (a detail pane), put an
  `Action<MzDismissIntent>` in `Actions` around the table, enabled while it is
  open.

## 5. Inline Editing, Validation & Clipboard (`MzTableEditing`, `MzTableClipboard`)

- **Requires `rowKey` on every row**: debug builds report a `FlutterError` on
  the first data row missing `rowKey` for all five data-following features
  (`editing`, `MzTableSelection.rows`, `rowDetails`, `tree` with
  `onExpansionChanged`, and `rowReordering`).
- **Edit modes (`MzEditMode`)**:
  - `MzEditMode.cell` — each `MzCellEditEnd` commits immediately.
  - `MzEditMode.row` — Tab moves across the row; stage each `MzCellEditEnd` into
    `pending`, commit `values` on `MzRowEditEnd` (with `validateRow: MzRowValidator`),
    but do not save them when it is `cancelled`.
    Answer in `onEdit` itself, before the table builds next: a cell you have
    staged then counts as staged, whatever its value, and one you stage no more
    as stored; if you store another value instead, your stored value of that
    column counts for the rest of the edit. What you do not answer, the row
    holds to its end, also when the stored value changes later. An app that
    stages late shows its old staged value until then. One that keeps the very
    value it stores already looks like one that does not answer, so refuse a
    value with `validate`.
    Set `rowEditors: MzRowEditors.all` (asserts `mode == MzEditMode.row`) to
    mount every editable cell in the row as a form, or `MzRowEditors.active`
    (default) for active-cell-only.
  - `MzEditMode.batch` — stage committed values in `pending` until the app saves
    or discards the batch.
- **Edit triggers & 10-key spreadsheet flow**:
  - `trigger: MzEditTrigger` selects the pointer gesture opening an editor:
    `MzEditTrigger.focusedTap` (default — first tap focuses, second tap edits),
    `MzEditTrigger.tap` (single click edits immediately),
    `MzEditTrigger.doubleTap` (double-click to edit), or
    `MzEditTrigger.manual` (keyboard/programmatic only).
  - `selectAllOnEdit: true` selects existing text when a text editor opens so
    typing immediately replaces the value.
  - `tabToEditable: true` skips read-only/feature columns on `Tab` /
    `Shift+Tab` during Enter-mode typing, and `enterMove: MzEnterMove`
    (`stay` default, `down`, or `nextEditable`) moves focus after committing
    with Enter.
- **Async saving indicators**: pass active saving cells via
  `MzTableEditing(saving: Map<Object, Set<Object>>)` (or `MzCellMarks.isSavingAt`
  for repaint-only updates) and choose `savingStyle: MzCellSavingStyle`
  (`line` default, `shimmer`, `spinner`, `dot`, or `none`) or a custom
  `savingPainter: MzCellSavingPainter`. A single table-level ticker runs only
  while cells are saving (0 active tickers when idle, `none`, or reduced
  motion), and saving cells stay immediately re-editable.
- **Custom input widgets**: wrap any caller-owned widget (such as a Material
  `TextField` or stepper) in `MzCellEditorHost` (receiving
  `MzCellEditorController`) inside `MzColumn.editor` or `editorFor` — see
  companion skill `mz-table-customization` for a complete guide.
- **Stable editor builders**: `MzTableEditing.editorFor` and `MzColumn.editor`
  are compared by identity — keep top-level functions or tear-offs stable so
  rebuilds do not unnecessarily remount open editors.
- **Lifecycle (`MzTableEditing.onEdit`)**: receives `MzCellEditEvent` subclasses:
  `MzCellEditStart`, `MzCellEditUpdate`, `MzCellEditEnd` (`oldValue`, `value`,
  `changed`, `reason`: `MzCellEditEndReason.enter` / `.tab` / `.arrow` / `.tap` /
  `.focusLeft` / `.escape`, `cancelled`, `validation`), and `MzRowEditEnd`.
  A focus the app moves to another widget as it hears of an end stays there: no
  next editor opens, and a row's edit ends. The table's own `focusNode` is no
  other widget: an open editor takes its focus.
  However the user leaves an editor, an end is reported: write or stage `value`
  only when `changed` is `true`. An edit the app itself ends reports none: it
  removes the row, the column or the table; disables the row, refuses the cell in
  `canActivate`, or drops its editor or `editing`; swaps the controller; moves
  the cursor; or calls `endEdit(cancel: true)`.
  A cell left as it was found keeps its stored value, neither parsed nor
  validated. `MzRowEditEnd.values` has the changed columns alone, those given up
  with Escape too, also when you staged none: do not save them when `cancelled`.
  Drop the row's `pending` then, and also when `values` is empty.
- **Dates**: a calendar date typed or picked is the day the cell then shows,
  also when `format` shows UTC values in local time; the time of day and UTC
  flag of the old value stay. Give a `parse` that reads what `format` writes
  when the text has a time of day in another zone than the value. A format of
  months or years alone shows those of the day given. A time other than
  midnight typed with the date is taken. To edit times (midnight too), give a
  `format` that shows them with `formatInEditor: true`: a typed date then
  replaces the whole value. A date picker's result stands as it is in a column
  that shows times; a picker of days alone completes with
  `details.valueOn(day)`, which keeps the time.
- **Checkboxes**: `null` shows as indeterminate and stays `null` until toggled.
- **Validation (`MzCellValidator` / `MzRowValidator`)**: return `null` (valid),
  a `String` (converted to error via `MzValidation.of`), or an `MzValidation`
  (`.error`, `.warning`, `.info` -> `MzValidationSeverity`). Errors refuse commit
  and keep the editor open; warnings/info accept with a note you can display via
  `MzTableEditing.errors`.
- **Fill & Undo/Redo**: `onFill: (MzCellFill)` (drag fill handle, Ctrl/Cmd+D,
  Alt+Shift+Down/Up), one report per action: read the values of `sourceRows`
  and write them to `targetRows` (enabled data rows in fill order; `series` is
  false for Ctrl/Cmd+D, which copies the source as it is),
  `onUndo: (MzEditUndo)`, `onRedo: (MzEditRedo)`.
- **Clipboard (`MzTableClipboard`)**: enables copy automatically (`copyHeaders: false`),
  and reports `onPaste(MzCellPaste)`, `onCut(MzCellCut)`, `onClear(MzCellClear)`.
  Empty the `cells` of a cut and a clear: `(row, columns)` as the table shows them.
  Write a paste to `event.targetRows` x `event.targetColumns`, skipping the
  `null`s of `event.values`; `event.overflow` holds the lines past the last row.
  A paste of cells this app copied also gives each cell's value:
  `event.sourceAt?.call(line, index)` returns an `MzCopiedCell` (`value`,
  `columnId`, `kind`). Write that where the column can hold it, and parse
  `event.values` otherwise: the text is rounded and formatted.
  Note: `clipboard:` does **not** auto-enable `navigation` or keyboard
  shortcuts — pair it with `navigation:` (or `selection:` / `editing:`) so
  keyboard copy/cut/paste/clear work. Use `mzFillRange(grid, height:, width:)`
  to tile blocks across a selection, and `mzToTsv` / `mzParseTsv` to serialize
  or parse tab-separated cell grids directly.
  to tile/expand a copied range.

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

class EditableTask {
  EditableTask(this.id, this.title, this.hours);

  final int id;
  String title;
  num hours;
}

class EditableTasksTable extends StatefulWidget {
  const EditableTasksTable({required this.tasks, super.key});

  final List<EditableTask> tasks;

  @override
  State<EditableTasksTable> createState() => _EditableTasksTableState();
}

class _EditableTasksTableState extends State<EditableTasksTable> {
  final Map<Object, Map<Object, MzValidation>> _errors = {};

  void _onEdit(MzCellEditEvent event) {
    if (event is! MzCellEditEnd || !event.changed) return;
    setState(() {
      final task = widget.tasks[event.row];
      if (event.columnId == 'title' && event.value is String) {
        task.title = event.value! as String;
      } else if (event.columnId == 'hours' && event.value is num) {
        task.hours = event.value! as num;
      }
      if (event.validation case final v?) {
        (_errors[event.rowId] ??= {})[event.columnId] = v;
      } else {
        _errors[event.rowId]?.remove(event.columnId);
      }
    });
  }

  @override
  Widget build(BuildContext context) => MzTable.builder(
    rowCount: widget.tasks.length,
    rowKey: (i) => widget.tasks[i].id,
    columns: [
      MzColumn(
        id: 'title',
        title: 'Task',
        text: (i) => widget.tasks[i].title,
        editor: (context, cell, draft) =>
            MzCellTextEditor(cell: cell, draft: draft),
        validate: (row, value) => (value as String? ?? '').trim().isEmpty
            ? const MzValidation.error('Title is required')
            : null,
      ),
      MzColumn(
        id: 'hours',
        title: 'Hours',
        numeric: true,
        type: MzColumnType.number(
          value: (i) => widget.tasks[i].hours,
          editable: true,
          validate: (row, value) {
            if (value == null || value < 0) {
              return const MzValidation.error('Must be >= 0');
            }
            if (value > 40) {
              return const MzValidation.warning('Exceeds 40 hours');
            }
            return null;
          },
        ),
      ),
    ],
    navigation: const MzTableNavigation.cells(),
    editing: MzTableEditing(
      errors: _errors,
      onEdit: _onEdit,
    ),
    clipboard: const MzTableClipboard(copyHeaders: true),
  );
}
```

## 6. Grouping, Tree, Row Details, Reordering, Swiping & Chrome

- **Grouping (`MzTableGrouping`)**:
  - Delegate supplies `rowRuns` (`MzTableRowRuns.build((add) => ...)`: runs of
    `MzTableRowKind.group(level:)`, `.row`, `.groupFooter(level:)`) and
    `groupAt` (`MzTableGroup`: `key`, `columnId`, `value`, `depth`, `count`,
    `collapsed`, `aggregates`, `selected`). With row selection also
    `hiddenRowKeys(start, end)`: the keys of the enabled rows its closed groups
    hide, for the group boxes and "select all".
  - `MzTableGrouping` configures `pinned: true`, `pinFooters: false`,
    `pinning: MzSliverPinning(release: MzPinRelease.atEnd, clipRows: true)`,
    `groupRowBuilder` (`MzTableGroupRowBuilder`), `footerBuilder`
    (`MzTableGroupFooterBuilder`), `decoration` (`MzGroupDecorationBuilder` ->
    `MzGroupDecoration`, `.card`, `.gutter`, `.rail`), `spacing`
    (`MzGroupSpacingBuilder` -> `MzSectionSpacing`), `groupedColumns`,
    `onGroupingChanged(MzGroupingChange)`, and `onExpansionChanged(MzExpansionChange)`.
  - Place `MzTableGroupPanel(columns:, grouping:, hint:, height:)` above the
    table for drag-to-group chips (`MzGroupChip`, `MzGroupChipDetails`,
    `MzGroupChipBuilder`).
- **Tree (`MzTableTree`, `MzTreeNode` & `MzTreeGuides`)**:
  - Delegate's `treeAt(index)` returns `MzTreeNode(depth:, hasChildren:, expanded:, isLastSibling:, ancestorLines:)`
    (`isLastSibling` and `ancestorLines` are optional and power exact connector
    elbows and ancestor rails; call `toTreeItemInfo()` for `MzTreeItemInfo`).
  - Pass `tree: MzTableTree(column:, indent:, guides:, onExpansionChanged:)`
    (apply via `change.applyTo(expandedKeys)`).
  - Paint zero-widget tree connector lines directly inside the tree column's
    clipped cell rect (RTL-aware, respecting horizontal scroll and pinned
    columns) via `MzTableTree.guides` or `MzTableToggleThemeData.guides`:
    - Built-in presets on `MzTreeGuides`: `.solid(cornerRadius:)`, `.dashed(cornerRadius:)`,
      `.rounded(dashed:)`, `.rail(...)`, `.thread(...)`, or `.custom(painter: MzTreeGuidePainter)`.
    - Supports solid colors and `Gradient` shaders for resting, hovered, and
      active states, `paintOrder` (`MzTreeGuidePaintOrder`), paint-only
      `Listenable? repaint`, O(1) gutter pointer hit-testing
      (`onGuideTap: MzTreeGuideTapCallback`, `onGuideHover: MzTreeGuideHoverCallback`),
      theme defaults via `MzTableToggleThemeData` (`guides`, `guideColor`,
      `guideHoverColor`, `guideActiveColor`, `guideStrokeWidth`, `guideHighlight`,
      smoothly animated with `MzAnimatedTableTheme`), and progressive
      path-traveling branch glow via
      `MzTreeGuideHighlight(direction: MzTreeGlowDirection.parentToChild | childToParent | bidirectional, effect: MzTreeGlowEffect.comet | trace | beam | pulse, effectBuilder: MzTreeGlowEffectBuilder, alwaysGlowWhen: MzTreeGuideGlowPredicate, duration:, curve:)`.
- **Row details (`MzRowDetails`)**:
  - `MzRowDetails(builder: MzRowDetailsBuilder, expanded: Set<Object>, onExpansionChanged:, toggleColumn:)`
    renders an expandable detail panel below expanded rows.
- **Row reordering (`MzRowReordering`)**:
  - `onReorder: (MzRowReorderEvent)` delivers `MzRowReorderStart`,
    `MzRowReorderUpdate`, and `MzRowReorderEnd` (`move: MzRowMove`,
    `MzRowNeighbour` `before`/`after`, `applyTo(rows)`).
  - Configure `pickup:` (`MzRowPickup.handle`, `.drag`, `.longPress`),
    `showHandleColumn: true` (`MzRowReordering.handleColumnId`), or embed
    `MzRowDragHandle(child:)` inside a cell.
  - Customize visuals with `feedbackBuilder:` (`MzRowDragDetails`),
    `sourceMode:` (`MzDragSourceMode.hidden` / `.ghost` / `.original`),
    `dropIndicator:` / `groupDropIndicator:` (`MzDropIndicator`:
    `MzLineDropIndicator`, `MzHighlightDropIndicator`, `MzSectionDropIndicator`
    with `MzSectionDropArea`), `displaceRows: true`, `dropOntoGroups: true`,
    `canDrag`, `canDrop`, `dragItems`.
- **Row swiping (`MzRowSwiping`)**:
  - `start:` / `end:` lists of `MzSwipeAction(label:, onPressed:, icon:, destructive:, color:, foregroundColor:)`
    (`MzSwipeSide.start` / `.end`, styled via `MzSwipeActionThemeData`, custom
    strip via `MzSwipeActionsBuilder` / `MzSwipeActionsDetails`).
- **Gestures & Context Menu**:
  - `gestures: MzTableGestures(onRowTap:, onRowDoubleTap:, onRowSecondaryTap:, onRowLongPress:, onCellTap:, onCellHover:)`:
    `MzRowGestureCallback` handlers return `MzGestureResult.forwarded` to let
    default table selection/context-menu handling run or
    `MzGestureResult.handled` to suppress it.
    tap callbacks deliver `MzRowTapDetails` (`index`, `rowKey`, `column`,
    `cell`, `globalPosition`, `localPosition`, `kind`, `count`), while
    `onCellHover` delivers `MzTableVicinity?`.
  - `contextMenuBuilder:` (`MzTableContextMenuBuilder` -> `MzTableContextMenuDetails`)
    builds `MzTableContextMenu` (non-Material) or `MzTableMaterialContextMenu`
    (from `package:mz_table/material.dart`).
- **Footer, Status Bar & Placeholder**:
  - `footer: MzTableFooter(cellBuilder: MzFooterCellBuilder)` or
    `MzTableFooter.totals(totals:, label:, labelColumn:, height:, decoration:)`:
    `MzTableFooter.totals` only renders `totals[column.id]` for columns whose
    `MzColumn.aggregate` is non-null (otherwise the first non-aggregated column
    shows `label` / `'Total'`).
  - `MzTableStatusBar(controller:, delegate:, items: [MzStatusItem.rowCount(), MzStatusItem.selectedCount(), MzStatusItem.range(aggregates: MzRangeAggregates), MzStatusItem.custom(...)], totalRows:, selectedRowCount:)`
    with `MzRangeAggregate` (`count`, `sum`, `average`, `min`, `max`). Pass
    `selectedRowCount:` explicitly — `MzStatusItem.selectedCount()` stays
    hidden when `selectedRowCount` is `null`.
  - `placeholder: const MzTablePlaceholder()` styles `MzTableRowKind.placeholder`
    rows (e.g. during async paging).

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

typedef FolderItem = ({int id, String name, int depth, bool hasChildren});

class TreeReorderTable extends StatefulWidget {
  const TreeReorderTable({required this.items, super.key});

  final List<FolderItem> items;

  @override
  State<TreeReorderTable> createState() => _TreeReorderTableState();
}

class _TreeReorderTableState extends State<TreeReorderTable> {
  late List<FolderItem> _items = [...widget.items];
  Set<Object> _expanded = const {};

  @override
  Widget build(BuildContext context) => MzTable.builder(
    rowCount: _items.length,
    rowKey: (i) => _items[i].id,
    dataVersion: (_items, _expanded),
    treeAt: (i) => MzTreeNode(
      depth: _items[i].depth,
      hasChildren: _items[i].hasChildren,
      expanded: _expanded.contains(_items[i].id),
    ),
    columns: [
      MzColumn(
        id: 'name',
        title: 'Item',
        aggregate: MzAggregate.count,
        text: (i) => _items[i].name,
      ),
    ],
    tree: MzTableTree(
      column: 'name',
      onExpansionChanged: (change) =>
          setState(() => _expanded = change.applyTo(_expanded)),
    ),
    rowReordering: MzRowReordering(
      pickup: MzRowPickup.handle,
      dropIndicator: const MzLineDropIndicator(),
      onReorder: (event) {
        if (event is MzRowReorderEnd && !event.cancelled) {
          setState(() => _items = event.applyTo(_items));
        }
      },
    ),
    footer: MzTableFooter.totals(totals: {'name': '${_items.length} items'}),
  );
}
```
