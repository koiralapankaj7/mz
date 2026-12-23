---
name: mz-table-tables
description: >-
  Use when building, styling, optimizing, or debugging a Flutter data table
  with package:mz_table (MzTable or MzSliverTable): direct domain objects
  without item wrappers; columns and column groups (MzColumn, MzColumnGroup,
  MzColumnWidth, MzColumnType); pinning columns and rows with MzPinBudget on
  narrow viewports; sorting, filtering (MzTableFiltering, MzValueChecklist),
  row/cell/column selection (MzSelectedRows, MzCellRangeController,
  MzCheckboxColumn), keyboard navigation and intents, inline editing and
  validation (MzTableEditing, MzEditDraft), clipboard and fill-range, grouped
  rows and tree hierarchies, row details, row reordering and swiping, footers
  and status bars, 120 FPS performance with MzMountPacing and dataVersion,
  MzTableTheme, MzTableLocalizations, or Material defaults via
  package:mz_table/material.dart (MzMaterialTableTheme, MzTablePager).
---

# `mz_table` — Virtualized Data Tables & Features

Import `package:mz_table/mz_table.dart` for the core table engine (`MzTable`
box widget and `MzSliverTable` sliver widget). Core never imports Material or
Cupertino — import `package:mz_table/material.dart` for Material defaults
(`MzMaterialTableTheme`, `MzMaterialTableSlots`, `MzTableThemeExtension`,
`MzTableMaterialContextMenu`, `MzTablePager`).

## Quick Decision Guide

| Goal | Use | Deep Guide |
|---|---|---|
| Self-scrolling box table | `MzTable.builder(...)` or `MzTable(delegate:, columns:)` | [`references/scrolling-performance-theming.md`](references/scrolling-performance-theming.md) |
| Table inside a `CustomScrollView` | `MzSliverTable.builder(...)` or `MzSliverTable(delegate:, columns:)` | [`references/scrolling-performance-theming.md`](references/scrolling-performance-theming.md) |
| Columns, bands, widths, types, resize/reorder/hide/menu/panel | `MzColumn`, `MzColumnGroup`, `MzColumnWidth`, `MzColumnType`, `MzColumnResizing`, `MzColumnReordering`, `MzColumnHiding`, `MzColumnMenu`, `MzColumnPanel` | [`references/columns-and-pinning.md`](references/columns-and-pinning.md) |
| Pinning columns & rows, narrow-viewport budgets | `MzColumn(pin: MzColumnPin.*)` + `MzTablePinning(leadingRowCount:, trailingRowCount:, budget: MzPinBudget(...))` | [`references/columns-and-pinning.md`](references/columns-and-pinning.md) |
| Sorting, filtering, value checklists | `MzTableSorting`, `MzTableFiltering`, `MzValueChecklist` | [`references/features-and-interaction.md`](references/features-and-interaction.md) |
| Row, cell-range, or column selection + checkboxes | `MzTableSelection.rows` / `.cells` / `.columns`, `MzSelectedRows`, `MzCheckboxColumn`, `MzCellRangeController` | [`references/features-and-interaction.md`](references/features-and-interaction.md) |
| Keyboard cursor, shortcuts & intents | `MzTableNavigation.rows` / `.cells`, `MzTableController`, `MzTableIntent` | [`references/features-and-interaction.md`](references/features-and-interaction.md) |
| Inline cell/row/batch editing, custom input host, saving visuals, triggers, validation, fill & clipboard | `MzTableEditing`, `MzEditTrigger`, `MzEnterMove`, `MzCellSavingStyle`, `MzCellEditorHost`, `MzEditDraft`, `MzValidation`, `MzTableClipboard`, `mzFillRange` | [`references/features-and-interaction.md`](references/features-and-interaction.md) |
| Grouped rows, trees, row details, row reorder & swipe | `MzTableGrouping`, `MzTableTree`, `MzRowDetails`, `MzRowReordering`, `MzRowSwiping`, `MzTableGestures` | [`references/features-and-interaction.md`](references/features-and-interaction.md) |
| Totals footer, status bar, pager & animated theme | `MzTableFooter`, `MzTableStatusBar`, `MzTableTheme`, `MzAnimatedTableTheme`, `MzMaterialTableTheme`, `MzTablePager` | [`references/scrolling-performance-theming.md`](references/scrolling-performance-theming.md) |
| 120 FPS tuning for large tables or heavy widget cells | `dataVersion`, `itemExtent`, `mountOverFrames`, `MzTablePerformance(pacing: MzMountPacing(...))` | [`references/scrolling-performance-theming.md`](references/scrolling-performance-theming.md) |
| Complete exported API (all 325 symbols across all 3 barrels) | Exact signatures & defaults | [`references/api-cheatsheet.md`](references/api-cheatsheet.md) |
| Custom cell painters, cell marks, `MzCellEditorHost` / custom editors, interactive `MzCellTooltips`, `MzCellStyle.inputField`, custom rows/headers, `MzTableSlots`, or `extension.dart` | `MzCellPainter`, `MzCellMarks`, `MzCellEditorHost`, `MzCellTooltips`, `MzCellStyle.inputField`, `MzTableRow.cells`, `MzTableSlots`, `MzTextCache`, `MzTableForeground` | Companion skill `mz-table-customization` |

## 12 Golden Rules & Production Pitfalls ("Never Do This")

1. **Direct domain objects `T` — never wrap rows**: `mz_table` has no item
   wrapper class (no `CVItem`). Columns read your domain list by row index
   (`text: (row) => orders[row].customer`), just like `ListView.builder`.
2. **The table renders; the app owns the data**: `mz_table` never sorts,
   filters, groups, totals, or mutates your rows. Every feature takes the
   current state (`sortKeys`, `inputs`, `selected`, `pending`) and reports
   changes via callbacks (`onSort`, `onChanged`, `onEdit`, `onReorder`). Update
   your data and rebuild.
3. **Always pass `rowKey` (and `indexOfRowKey`) for dynamic data**: selection,
   the keyboard cursor, open edits, pending values, and validation errors track
   rows by key across sorts, filters, and inserts. Missing `rowKey` on the
   first data row reports a `FlutterError` in debug builds for all five
   data-following features (`editing`, `MzTableSelection.rows`, `rowDetails`,
   `tree` with `onExpansionChanged`, and `rowReordering`), and debug paint
   asserts no two visible data rows share a key.
4. **Bump `dataVersion` whenever row order, kinds, or heights change in place**:
   while `dataVersion` stays equal (and `rowCount` matches), a new delegate
   skips the O(N) structural rescan (row keys, kinds, heights) while still
   reading visible cells fresh on build. Pass a new `dataVersion` (such as a
   new list reference or integer counter) after mutating your list in place.
5. **Keep `columns:` in a field or state, and apply column events back**:
   allocating fresh `MzColumn` objects on every build forces the table to
   re-read them. During resize/reorder drags the table shows a live preview; at
   the End event, update your list (`setState(() => columns = event.applyTo(columns))`),
   otherwise the column snaps back. Features without their callback (`onResize`,
   `onReorder`, `onPinChanged`, `onChanged`) hide their handles and menu items.
6. **Use `MzSliverTable` inside `CustomScrollView`**: never nest `MzTable`
   inside a scrollable expecting shared scroll physics or pinned headers across
   slivers. `MzTable` is a self-scrolling box wrapper around `MzSliverTable`.
7. **Prefer painted cells (`text` / `richText` / `paint`) over `cellBuilder`
   for 120 FPS**: painted cells draw paragraphs directly through the table's
   `MzTextCache` with zero widgets per cell. When widget cells are heavy, keep
   `addRepaintBoundaries: true` (default) and enable `mountOverFrames: true` or
   `performance: MzTablePerformance(pacing: MzMountPacing(...))`.
8. **Leave `itemExtent` and `itemExtentBuilder` null for text-scaling
   accessibility**: fixed row heights clip text at 200% text scale. Set
   `itemExtent` only when fixed row geometry is required and text truncation is
   acceptable (or compute scaled extents in `itemExtentBuilder`).
9. **Configure `MzPinBudget` when pinning columns on narrow viewports**:
   without a budget (`MzTablePinning(budget: MzPinBudget(...))`), wide leading
   and trailing pinned columns can squeeze the scrollable body to near zero on
   phones or split-screen layouts.
10. **Grouped delegates MUST provide `rowRuns` and `groupAt`**: hand the groups
    over as `MzTableRowRuns` (a group row, its rows, a footer), made with the
    data and kept with it, and `groupAt(index)` (returning `MzTableGroup`).
    `rowKindAt` and `groupRowOf` follow from the runs: leave them out. Only a
    source that cannot tell its groups gives those two instead; the table then
    asks for every row on new data.
11. **`MzTableTheme` holds values; `MzMaterialTableTheme` supplies Material
    UI**: wrap `MaterialApp(builder: MzMaterialTableTheme.builder)` (from
    `package:mz_table/material.dart`) to install Material column menus, filter
    dialogs, date pickers, editor boxes, scrollbars, and to bridge
    `MzTableThemeExtension` from `ThemeData.extensions`.
12. **Inline editing needs an editor and staged `pending` state for row/batch
    modes**: a cell only opens an editor when the column provides `editor:`,
    uses a typed column with `editable: true` (`MzColumnType.number`, `.date`,
    `.boolean`, `.choice`), or `MzTableEditing.editorFor` returns one. In
    `MzEditMode.row` and `MzEditMode.batch`, stage committed `MzCellEditEnd`
    values and pass them back in `MzTableEditing(pending:, errors:)`.

## Progressive-Disclosure References

Read only the reference relevant to your task:

- [`references/columns-and-pinning.md`](references/columns-and-pinning.md) —
  `MzColumn`, `MzColumnGroup`, `MzColumnType`, `MzColumnWidth` variants,
  `MzColumnPlan`, resizing, reordering, hiding, column menu & panel, column/row
  pinning, `MzPinBudget`, and `MzPinShadow`.
- [`references/features-and-interaction.md`](references/features-and-interaction.md) —
  Sorting, filtering & `MzValueChecklist`, row/cell/column selection &
  `MzCheckboxColumn`, keyboard navigation & `MzTableIntent`s, inline editing &
  validation, clipboard & `mzFillRange`, grouping & `MzGroupDecoration`, tree,
  row details, row reordering & swiping, gestures, context menu, footer, and
  status bar.
- [`references/scrolling-performance-theming.md`](references/scrolling-performance-theming.md) —
  `MzTable` vs `MzSliverTable`, delegates, `MzTableController`, 120 FPS tuning
  (`MzTablePerformance`, `MzMountPacing`, `dataVersion`), scrollbars &
  `MzTableHorizontalScroll`, `MzTableThemeData`, `MzTableBorder`,
  `MzTableLocalizations`, and `package:mz_table/material.dart`.
- [`references/api-cheatsheet.md`](references/api-cheatsheet.md) —
  Complete symbol-by-symbol reference for all **325 exported symbols** across
  `mz_table.dart`, `material.dart`, and `extension.dart`.

## Minimal Executable Example

A direct-object `MzTable.builder` with stable `rowKey`, leading pin, sorting,
row selection, cell navigation, grouped `MzTableBuilderDelegate`, and column
resize event application:

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

class Person {
  const Person(this.id, this.name, this.team, this.age);
  final int id;
  final String name;
  final String team;
  final int age;
}

final people = [
  const Person(1, 'Carol', 'Ops', 41),
  const Person(2, 'Alice', 'Dev', 30),
  const Person(3, 'Bob', 'Dev', 25),
];

/// A column reads the row it paints by index, as `ListView.builder`'s
/// itemBuilder does: here row `i` is `people[i]`.
final columns = <MzColumnNode>[
  MzColumn(
    id: 'name',
    title: 'Name',
    pin: MzColumnPin.leading,
    text: (row) => people[row].name,
  ),
  MzColumn(
    id: 'age',
    title: 'Age',
    width: const MzColumnWidth.fixed(80),
    numeric: true,
    value: (row) => people[row].age,
    text: (row) => '${people[row].age}',
  ),
];

/// The app sorts and selects; the table shows the result and reports.
Widget peopleTable({
  required List<MzSortKey> sort,
  required ValueChanged<MzSortChange> onSort,
  required MzSelectedRows selected,
  required ValueChanged<MzRowSelectionChange> onSelected,
}) => MzTable.builder(
  rowCount: people.length,
  // Keys let the selection and the cursor follow a row when rows move.
  rowKey: (row) => people[row].id,
  indexOfRowKey: (key) => switch (people.indexWhere((p) => p.id == key)) {
    -1 => null,
    final row => row,
  },
  columns: columns,
  sorting: MzTableSorting(sortKeys: sort, onSort: onSort),
  selection: MzTableSelection.rows(selected: selected, onChanged: onSelected),
  navigation: const MzTableNavigation.cells(),
);

/// The rows grouped by team, as laid out: a team's name (its group row),
/// then its people.
final teamRows = <Object>[
  for (final team in {for (final p in people) p.team}) ...[
    team,
    ...people.where((p) => p.team == team),
  ],
];

/// Which of [teamRows] are group rows, and how many rows each group has: made
/// with them and kept.
final teamRuns = MzTableRowRuns.build((add) {
  for (final team in {for (final p in people) p.team}) {
    add(1, kind: const MzTableRowKind.group(level: 0));
    add(people.where((p) => p.team == team).length);
  }
});

/// Group rows come from the delegate: a group row, then its rows.
MzTableDelegate groupedByTeam() => MzTableBuilderDelegate(
  rowCount: teamRows.length,
  rowKey: (i) => switch (teamRows[i]) {
    final Person p => p.id,
    final team => 'team:$team',
  },
  rowRuns: teamRuns,
  groupAt: (i) => switch (teamRows[i]) {
    final String team => MzTableGroup(
      key: 'team:$team',
      columnId: 'team',
      value: team,
      depth: 0,
      count: people.where((p) => p.team == team).length,
      collapsed: false,
    ),
    _ => null,
  },
);

void main() {
  final table = peopleTable(
    sort: const [MzSortKey('age', MzSortOrder.descending)],
    onSort: (request) {},
    selected: const MzSelectedRows({2}),
    onSelected: (change) {},
  );
  assert(table is MzTable, 'a box table over the list');

  // The selection is the app's value: keys, or all but some keys.
  assert(const MzSelectedRows({2}).contains(2), 'row 2 is selected');
  assert(
    const MzSelectedRows.allExcept({3}).contains(1),
    'all but row 3 is selected',
  );

  // A column's id defaults to its title.
  assert(const MzColumn(title: 'Team').id == 'Team', 'id from title');

  final grouped = groupedByTeam();
  assert(grouped.rowKindAt(0).isGroup, 'the first row is a group row');
  assert(grouped.rowKindAt(1).isRow, 'then a data row');
  assert(grouped.groupAt(0)!.count == 1, 'Ops has one person');

  // The columns are the app's: a resize, move, pin or hide reports its End
  // and the app applies it to its own list.
  final resized = const MzColumnResizeEnd(
    columnId: 'age',
    widths: {'age': 120},
    reason: MzColumnResizeReason.drag,
  ).applyTo(columns);
  assert(
    (resized[1] as MzColumn).width == const MzColumnWidth.fixed(120),
    'the app keeps the new width',
  );
}
```
