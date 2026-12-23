# Scrolling, Performance, Theming & Material

## 1. `MzTable` vs `MzSliverTable` & Delegates

- **`MzTable`**: self-scrolling box widget (`StatelessWidget` wrapping
  `MzSliverTable` inside a `CustomScrollView`). Adds box scroll parameters:
  `verticalDetails`, `primary`, `shrinkWrap`, `cacheExtent`, `clipBehavior`,
  `dragStartBehavior`, `keyboardDismissBehavior`, `restorationId`,
  `scrollBehavior`, `hitTestBehavior`.
- **`MzSliverTable`**: sliver widget (`StatefulWidget`) for direct placement in
  your own `CustomScrollView` alongside `SliverAppBar`, other tables, or
  `MzSliver`.
  - Static context helpers: `MzSliverTable.planOf(context)`,
    `MzSliverTable.maybePlanOf(context)`,
    `MzSliverTable.maybeControllerOf(context)`,
    `MzSliverTable.horizontalPositionOf(context)`,
    `MzSliverTable.focusModeOf(context)`.
- **Delegates (`MzTableDelegate` / `MzTableBuilderDelegate`)**:
  - Use `MzTable.builder(...)` / `MzSliverTable.builder(...)` for simple flat
    or tree lists (`rowCount`, `rowKey`, `indexOfRowKey`, `fitRows`, `treeAt`,
    `dataVersion`).
  - Use `MzTableBuilderDelegate` or subclass `MzTableDelegate` (optionally
    implementing `Listenable`) for grouped rows (`rowRuns` with
    `MzTableRowRuns`, `groupAt`), custom special rows (`MzTableRowKind.custom`,
    `buildSpecialRow` / `MzTableSpecialRowBuilder`), placeholder rows
    (`MzTableRowKind.placeholder`), and item-index mapping (`itemRowCount`,
    `itemIndexOf`).
- **Empty state**: `emptyBuilder` renders when `rowCount == 0`
  (`emptyHasScrollBody: true` fills remaining viewport).

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

Widget buildSliverTableScrollView(List<({int id, String label})> rows) =>
    CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(
          child: Padding(padding: EdgeInsets.all(16), child: Text('Summary')),
        ),
        MzSliverTable.builder(
          rowCount: rows.length,
          rowKey: (i) => rows[i].id,
          itemExtent: 40,
          columns: [
            MzColumn(id: 'label', title: 'Label', text: (i) => rows[i].label),
          ],
          emptyBuilder: (context) => const Center(child: Text('No rows')),
        ),
      ],
    );
```

## 2. `MzTableController` & `MzDefaultTableController`

`MzTableController` is optional (the table creates an internal one if omitted).
Create and dispose one yourself when sibling widgets (like `MzTableStatusBar`
or toolbars) need shared access to:

- `controller.cursor` (`MzCellCursor`) — focused cell position.
- `controller.range` (`MzCellRangeController`) — active cell/column ranges.
- `controller.draft` (`MzEditDraft`) — active inline edit draft.
- `controller.filterDraft(columnId)` — persistent `TextEditingController` for a
  column's filter box.
- `controller.revealCell(row, columnId, {duration, curve, alignment})` — scrolls
  vertically and horizontally to bring a cell into view.
- `controller.endEdit({bool cancel = false})` — commits or cancels an open edit.
- `controller.hasClients` — whether attached to a table.
- `controller.didChangeRows(rowGone)` — override in custom subclasses to keep
  extra row-keyed screen state synchronized.

`MzDefaultTableController(controller:, columnId:, child:)` shares a controller
across a subtree (`MzDefaultTableController.maybeOf(context, columns)`).

## 3. 120 FPS Performance Tuning

1. **Painted cells first**: `MzColumn.text` / `richText` / `paint` render
   through `MzTextCache` with zero widgets per cell.
2. **Column virtualization (`MzTablePerformance`)**:
   `performance: MzTablePerformance(columnCacheExtent: 200, pacing: ...)`
   (`MzTablePerformance.defaultColumnCacheExtent` is `200`) culls off-screen
   columns horizontally beyond `columnCacheExtent`.
3. **Progressive mounting (`mountOverFrames` & `MzMountPacing`)**:
   - For heavy `cellBuilder` rows with a declared `itemExtent`, set
     `mountOverFrames: true` (mounts visible rows over `MzSliverTable.mountFrames`
     frames instead of all on frame 1) or pass fine-grained
     `performance: MzTablePerformance(pacing: MzMountPacing(chunkedMountBudget:, mountTimeBudget:, progressiveMounting: true, progressiveJumps: true, mountBudgetIncludesLayout: true, placeholderBuilder:, firstLayoutFrames:))`
     (`mountBudgetIncludesLayout: true` is recommended for tables because
     building + laying out multi-column rows dominates frame time).
4. **Structural `dataVersion` & O(1) `indexOfRowKey`**:
   - Keep `dataVersion` constant when only non-structural cell text changes;
     bump it when order, row kinds, or row heights change.
   - Provide `indexOfRowKey` so key lookups stay O(1) on large tables.
5. **Extents**:
   - `itemExtent` (fixed height) or `itemExtentBuilder` (`MzTableItemExtentBuilder`,
     returning `null` for dynamic rows) eliminates measurement passes and makes
     every scroll offset exact. New rows cost nothing per row with `itemExtent`
     (grouped: with `rowRuns`). `itemExtentBuilder`, `MzTablePinning.rowPin` and
     groups told by `rowKindAt` are asked once for every row when the rows
     change (about 25 ms for a million rows in release Chrome on a laptop),
     never while scrolling or as a detail opens: answer from data at hand, and
     hold `dataVersion` while the rows stay the same.
   - `estimatedItemExtent` and `estimatedGroupRowExtent` sharpen scrollbar
     estimates for variable-height tables.
   - Leave `itemExtent` / `itemExtentBuilder` `null` when rows must expand for
     large accessibility text scales.

## 4. Synchronized Horizontal Scrolling & Scrollbars

- **`MzTableHorizontalScroll`**: wraps multiple tables or standalone
  `MzTableRow`s so their body columns scroll horizontally in lockstep:
  `MzTableHorizontalScroll(plans: [planA, planB], controller:, physics:, scrollbar:, restorationId:, dragStartBehavior:, child:)`.
  Asserts bounded width; `scrollbar: null` (default) builds no horizontal bar
  under Material's `ScrollBehavior` (pass `scrollbar: true` for the table's
  bottom scrollbar strip). Use `MzTableHorizontalScroll.none(child:)` to opt a
  nested table out.
- **Independent scroll areas**: drive body, leading scroll area, and trailing
  scroll area via `horizontalDetails`, `leadingAreaDetails`, and
  `trailingAreaDetails` (`ScrollableDetails`).
- **`MzTableScrollbars`** (configured on `MzTableThemeData.scrollbars`):
  - `vertical`, `horizontal`, `thickness`, `thumbVisibility`, `trackVisibility`.
  - `horizontalPlacement` / `verticalPlacement` (`MzScrollbarPlacement.overlay`,
    `.inside`, `.outside`).
  - `horizontalSpan` / `verticalSpan` (`MzScrollbarSpan.body`, `.table`).
  - `horizontalBeforeFooter`, `verticalClearsPinnedRows`, `gutterExtent`,
    `gutterSpacing`, `gutterColor`, `gutterDecoration`, `gutterLines`.
  - `style: MzScrollbarStyle(...)` and `builder: MzScrollbarBuilder`
    (`MzScrollbarDetails`).

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

Widget buildSyncedTables(
  List<MzColumnNode> columns,
  int topCount,
  int bottomCount,
) {
  final plan = MzColumnPlan(columns);
  return MzTableHorizontalScroll(
    plans: [plan],
    child: Column(
      children: [
        MzTableRow.header(plan: plan),
        Expanded(
          child: MzTable.builder(
            rowCount: topCount,
            header: null,
            columns: columns,
          ),
        ),
        Expanded(
          child: MzTable.builder(
            rowCount: bottomCount,
            header: null,
            columns: columns,
          ),
        ),
      ],
    ),
  );
}
```

## 5. Theming, Design Tokens & Localizations

Look resolves most-specific first: widget parameter (`MzTable.style`,
`MzColumn.cellStyle`, `MzColumn.headerStyle`) -> nearest `MzTableTheme`
(`MzTableTheme.merge` layers over ambient) -> `MzTableThemeData.fromTokens`
derived from `MzTableTokens` (via `MzTableThemeData.tokens`,
`MzMaterialTableTheme` / `mzTableTokensFromMaterial` in
`package:mz_table/material.dart`, or neutral platform-brightness fallback).

- **Design tokens**: `MzTableTokens` (`.of`, `.maybeOf`, `.fallback`,
  `.fallbackDark`), `MzTableColors` (`.neutral`, `.neutralDark`),
  `MzTableDensity` (`compact`, `standard`, `comfortable`), `MzTableTypography`,
  `MzTableRadii`, `MzTableMotion`, `MzTableIcons`, `MzTableIconRole`,
  `MzTableIconBuilder`, plus `mzTableTokensFromMaterial`,
  `mzTableColorsFromColorScheme`, and `mzTableTypographyFromTextTheme` in
  `package:mz_table/material.dart`.
- **`MzTableThemeData`**:
  - Surface & sizing: `color`, `shape`, `elevation`, `shadowColor`,
    `dataRowHeight`, `withDensity(MzTableDensity)`.
  - Row band themes (`MzTableRowThemeData`: `height`, `decoration`, `textStyle`,
    `cellStyle`): `headerTheme`, `footerTheme`, `bandTheme`, `groupTheme`,
    `filterRowTheme`, `groupPanelTheme`.
  - Data row defaults: `rowDecoration` (no-state value is base; states paint
    over it), `stripeDecoration`, `rowTextStyle`, `cellStyle`.
  - Component sub-themes: `cellTheme` (`MzTableCellThemeData` — including
    canvas-painted resting editable-cell styling via
    `editableCellStyle: MzCellStyle.inputField(...)` and `editableCellInset`
    with zero widgets until editing starts, plus async saving defaults
    `savingColor`, `savingStyle`, `savingAlignment`, `savingThickness`,
    `savingSize`, `savingPeriod`, `savingPainter`),
    `headerCellTheme` (`MzTableHeaderCellThemeData`), `toggleTheme`
    (`MzTableToggleThemeData` — including `guides`, `guideColor`,
    `guideHoverColor`, `guideActiveColor`, and `guideStrokeWidth`),
    `selectionCheckbox` (`MzCheckboxStyle`),
    `swipeActionTheme` (`MzSwipeActionThemeData`), `editorTheme`
    (`MzCellEditorThemeData`), `border` (`MzTableBorder`: `.all`, `.horizontal`,
    `.vertical`), `pinTheme` (`MzTablePinThemeData`), `scrollbars`
    (`MzTableScrollbars`).
- **Animated theme transitions (`MzAnimatedTableTheme` & `MzTableThemeDataTween`)**:
  - Wrap a subtree in `MzAnimatedTableTheme(data:, duration:, curve:, onEnd:, child:)`
    to smoothly interpolate `MzTableThemeData` (colors, light/dark tokens,
    density row heights, borders, and tree guides via `MzTableThemeData.lerp`)
    in both Material and standalone non-Material apps.
  - Use `MzTableThemeDataTween(begin:, end:)` directly with custom
    `AnimationController`s when explicit animation control is needed.
- **Localizations & semantics**:
  - `MzTableLocalizations.of(context)` provides all UI strings (defaults to
    `DefaultMzTableLocalizations` in English without a delegate).
    `MzTableLocalizations.delegate` is English-only (`en`); for additional
    locales, subclass `DefaultMzTableLocalizations` (rather than implementing
    `MzTableLocalizations` from scratch) and provide a custom
    `LocalizationsDelegate<MzTableLocalizations>`.
  - Customize screen-reader announcements via `MzTableSemanticsLabels`
    (`cellPosition: MzCellPositionLabel`, `rowPosition`, `tableSummary`,
    `sortedAscending`, `sortedDescending`, `filtered`, `sortHint`, `sortPriority`).

## 6. Material Integration (`package:mz_table/material.dart`)

Import `package:mz_table/material.dart` in Material apps:

- **`MzMaterialTableTheme`**: installs 15 of the 16 `MzTableSlots` with
  `MzMaterialTableSlots` (leaving `swipeActionsBuilder` to core defaults) and
  bridges `MzTableThemeExtension` from `ThemeData.extensions` into
  `MzTableTheme`, preserving any **outer** `MzTableTheme` or custom
  `MzTableSlots` already in scope. Must sit inside `MaterialApp` (reads
  `Theme.of(context)`) — wire app-wide with
  `MaterialApp(builder: MzMaterialTableTheme.builder)`.
- **`MzTableThemeExtension`**: stores `MzTableThemeData` in `ThemeData.extensions`
  so light/dark theme transitions lerp smoothly.
- **`MzMaterialTableSlots`**: static Material implementations for every slot
  (`columnMenu`, `showFilterDialog`, `showFilterBox`, `filterBox`, `filterInput`,
  `columnChooser`, `columnPanel`, `showSideSheet`, `choicePicker`, `groupChip`,
  `tooltip`, `editorBox`, `checkbox`, `scrollbar`, `showDatePicker`) plus
  `MzMaterialTableSlots.decoratedEditors(decorationBuilder: MzCellEditorDecorationBuilder, child:)`.
- **`MzTableMaterialContextMenu`**: platform-adaptive context menu
  (`MzTableMaterialContextMenu(details:, buttonItems:)` or `.popup(details:, sections:)`).
  Automatically prepends Copy (when `details.copy != null`, e.g. with
  `clipboard:`) and `details.rowActions` — do not duplicate Copy in
  `buttonItems`. On the default constructor, custom `buttonItems` callbacks
  must call `details.hide()` (`.popup` closes automatically).
- **`mzCellStyleFromInputDecoration(context, decoration:)`**: converts any
  Material `InputDecoration` (`OutlineInputBorder`, `UnderlineInputBorder`,
  `InputBorder.none`, `enabledBorder` / `focusedBorder` / `disabledBorder`,
  `filled` / `fillColor`, `hoverColor`, `contentPadding`), resolved over
  `Theme.of(context).inputDecorationTheme`, into a Canvas-painted `MzCellStyle`
  for `MzTableCellThemeData.editableCellStyle`.
- **`MzTablePager`**: Material pagination bar (`page`, `pageSize`, `totalRows`,
  `onPageChanged`, `pageSizes`, `onPageSizeChanged`).

```dart
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';

class MaterialTableApp extends StatefulWidget {
  const MaterialTableApp({super.key});

  @override
  State<MaterialTableApp> createState() => _MaterialTableAppState();
}

class _MaterialTableAppState extends State<MaterialTableApp> {
  int _page = 0;
  int _pageSize = 25;

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: ThemeData(
      extensions: const [
        MzTableThemeExtension(
          MzTableThemeData(
            dataRowHeight: 40,
            border: MzTableBorder.horizontal(BorderSide(color: Colors.black12)),
          ),
        ),
      ],
    ),
    builder: MzMaterialTableTheme.builder,
    home: Scaffold(
      body: Column(
        children: [
          Expanded(
            child: MzTable.builder(
              rowCount: _pageSize,
              rowKey: (i) => _page * _pageSize + i,
              columns: [
                MzColumn(
                  id: 'item',
                  title: 'Item',
                  text: (i) => 'Row ${_page * _pageSize + i + 1}',
                ),
              ],
              navigation: const MzTableNavigation.cells(),
              clipboard: const MzTableClipboard(),
              contextMenuBuilder: (context, details) =>
                  MzTableMaterialContextMenu(
                    details: details,
                    buttonItems: [
                      ContextMenuButtonItem(
                        label: 'Inspect',
                        onPressed: () {
                          details.hide();
                        },
                      ),
                    ],
                  ),
            ),
          ),
          MzTablePager(
            page: _page,
            pageSize: _pageSize,
            totalRows: 250,
            pageSizes: const [25, 50, 100],
            onPageChanged: (p) => setState(() => _page = p),
            onPageSizeChanged: (s) => setState(() {
              _pageSize = s;
              _page = 0;
            }),
          ),
        ],
      ),
    ),
  );
}
```
