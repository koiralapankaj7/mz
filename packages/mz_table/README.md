<div align="center">

# mz_table

**Virtualized enterprise data table for Flutter (`MzTable` & `MzSliverTable`) — 100k+ rows, 365+ columns, pinned bands, inline editing, and spreadsheet-grade range selection.**

[![pub package](https://img.shields.io/pub/v/mz_table.svg)](https://pub.dev/packages/mz_table)
[![CI](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml/badge.svg)](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml)
[![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_table)](https://codecov.io/gh/koiralapankaj7/mz)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)

![120 FPS Web](https://img.shields.io/badge/web%20CanvasKit-120%20FPS-blueviolet)
![Scale](https://img.shields.io/badge/scale-100k%2B%20rows%20%7C%20365%2B%20cols-orange)
![Data Agnostic](https://img.shields.io/badge/architecture-data--agnostic-02569B?logo=flutter&logoColor=white)
![Coverage](https://img.shields.io/badge/coverage-99%25-brightgreen)

[Features](#features) • [Showcase](#showcase) • [Why mz_table?](#why-mz_table) • [Quick Start](#quick-start) • [Settings Matrix](#feature-settings) • [Recipes](#recipes) • [Theming](#theming--material-slots) • [Example Gallery](#example-gallery) • [AI Skills](#bundled-ai-skills)

<br />

![mz_table live demo showing pinned columns, smooth scroll, sorting, cell range selection, and inline editing](doc/screenshots/playground_demo.webp)
<br />
<sub>Pinned columns, smooth virtualized scrolling, sorting, cell range selection, and inline editing — powered by a single engine for <code>MzTable</code> and <code>MzSliverTable</code>.</sub>

</div>

---

> **`mz_table`** provides two widgets on one engine: `MzTable` (a box that scrolls itself) and `MzSliverTable` (a sliver for your own `CustomScrollView`). The table is **stateless about your data** — just like `ListView.builder`, your app owns the rows and columns, and every optional feature is a single settings object (`null` means off and costs nothing).

## Platform Support

| Android | iOS | Web | macOS | Windows | Linux |
| :---: | :---: | :---: | :---: | :---: | :---: |
| ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>⚡ 2D Virtualization at 120 FPS</strong><br />
      Rows lay out lazily via <code>mz_slivers</code> and off-viewport columns are culled (<code>MzTablePerformance.columnCacheExtent</code>). Painted text cells draw directly with <code>dart:ui</code> paragraphs, and optional <code>mountOverFrames</code> spreads heavy widget rows across frames.
    </td>
    <td width="50%" valign="top">
      <strong>📌 Unified Column &amp; Row Pinning</strong><br />
      Pin columns leading, trailing, sticky-on-scroll (<code>leadingWhenScrolledPast</code>), or into independent pinned scroll areas (<code>leadingScrollArea</code>), plus leading/trailing pinned rows with narrow-viewport <code>budget</code> control.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>✏️ Inline Cell &amp; Row Editing</strong><br />
      Typed editors, pluggable custom inputs (<code>MzCellEditorHost</code> / <code>MzCellEditorController</code>), configurable edit triggers (<code>MzEditTrigger</code>, <code>selectAllOnEdit</code>, <code>tabToEditable</code>, <code>enterMove</code>), canvas-painted input-field styling (<code>MzCellStyle.inputField</code>), async saving indicators (<code>MzCellSavingStyle</code> / <code>MzCellSavingPainter</code>), validation popovers, drag-to-fill series (<code>onFill</code>), and undo/redo hooks — keyed by row identity.
    </td>
    <td width="50%" valign="top">
      <strong>📋 Spreadsheet Selection &amp; Clipboard</strong><br />
      Row, cell-range, and column selection, <kbd>↑</kbd> <kbd>↓</kbd> <kbd>←</kbd> <kbd>→</kbd> / <kbd>Tab</kbd> keyboard cursor navigation, multi-cell copy/paste/cut/clear, and TSV serialization (<code>mzToTsv</code> / <code>mzParseTsv</code>).
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>🗂️ Grouping, Trees &amp; Row Details</strong><br />
      Pinned group headers and summary footers, expandable tree columns, master-detail expandable panels (<code>MzRowDetails</code>), merged cells, row swipe actions, and drag-and-drop row/column reordering.
    </td>
    <td width="50%" valign="top">
      <strong>🎨 Tokenized Theming &amp; Pluggable Slots</strong><br />
      Layered styling (<code>MzTableTokens</code> → <code>MzTableTheme</code> / <code>MzAnimatedTableTheme</code> → <code>MzTableStyle</code> → <code>MzCellStyle</code>), pluggable UI slots (<code>MzTableSlots</code> + <code>package:mz_table/material.dart</code>), full RTL support, and localization.
    </td>
  </tr>
</table>

## Showcase

| Light Playground & Column Controls | Dark Mode & RTL Mirroring |
| :---: | :---: |
| ![Light theme playground with pinned columns, search, sorting, and status pills](doc/screenshots/playground_light.png)<br /><sub>Light theme with pinned columns, sorting, and status cells</sub> | ![Dark theme right-to-left mirrored data table with pinned columns, merged cells, and expanded detail panel](doc/screenshots/dark_rtl.png)<br /><sub>Dark theme RTL with merged cells and expanded row details</sub> |
| **Inline Editors & Validation** | **Range Selection, Fill & Pinning** |
| ![Inline cell editors with validation popovers and staged row edits](doc/screenshots/editors_validation.png)<br /><sub>Typed cell editors with live validation popovers</sub> | ![Spreadsheet cell range selection, drag fill handle, and pinned columns](doc/screenshots/range_fill_pinned.png)<br /><sub>Spreadsheet range selection, fill handle, and pinned bands</sub> |

<div align="center">

**Grouped Rounded Section Cards & Summary Footer**

![Grouped rounded section cards with checkboxes, filter chips, status pills, and summary footer](doc/screenshots/showcase_log.png)
<br />
<sub>Grouped rounded section cards with checkboxes, filter chips, status pills, and pinned summary footer</sub>

</div>

## Why `mz_table`?

| Capability | `mz_table` | Flutter `DataTable` / `PaginatedDataTable` |
| --- | :---: | :---: |
| Lazy row **and** column virtualization (100k+ rows, 365+ cols) | ✅ | ❌ (builds all cells eagerly) |
| Both box (`MzTable`) and sliver (`MzSliverTable`) widgets | ✅ | ❌ |
| Leading, trailing, sticky & scroll-area pinned columns + rows | ✅ | ❌ |
| Spreadsheet cell range selection, fill handle & clipboard | ✅ | ❌ |
| Inline cell/row editing with validation & undo/redo | ✅ | ❌ |
| Column resize, reorder, hide, minimize, auto-fit & groups | ✅ | ❌ |
| Grouped sections, trees, merged cells & expandable details | ✅ | ❌ |
| Data-agnostic (works with any state manager or `mz_collection`) | ✅ | `DataTableSource` only |

## Installation

```sh
flutter pub add mz_table
```

Import `mz_table.dart` (and optionally `material.dart` for Material slots, editors, filter inputs, and context menus):

```dart
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/material.dart';
```

## Quick Start

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

class Person {
  const Person(this.id, this.name, this.age);
  final int id;
  final String name;
  final int age;
}

const people = [Person(1, 'Carol', 41), Person(2, 'Alice', 30)];

final columns = <MzColumnNode>[
  MzColumn(id: 'name', title: 'Name', text: (row) => people[row].name),
  MzColumn(
    id: 'age',
    title: 'Age',
    width: const MzColumnWidth.fixed(80),
    text: (row) => '${people[row].age}',
  ),
];

Widget peopleTable() => MzTable.builder(
  rowCount: people.length,
  rowKey: (row) => people[row].id,
  columns: columns,
);
```

> **Key design principles:**
> - **Hold `columns` in state:** Column widths, order, pins, visibility, and group expansion live in your `columns` list. User gestures emit events with `event.applyTo(columns)` so you stay in control.
> - **Keyed rows:** Focus, selection, open edits, staged values, and validation follow `rowKey` when rows move or update. Pass `dataVersion` when order/kinds/heights change to skip full-table passes on rebuilds.
> - **Use inside `CustomScrollView`:** `MzSliverTable.builder` and `MzSliverTable(delegate:)` accept the exact same API as `MzTable`.

## Feature Settings

Every optional feature is a single parameter (`null` = off, zero cost):

| Parameter | Settings Object | Emitted Events / Callbacks |
| --- | --- | --- |
| `sorting` | `MzTableSorting(sortKeys:, onSort:)` | `MzSortChange` |
| `filtering` | `MzTableFiltering(onChanged:)` | `MzFilterChange` |
| `selection` | `MzTableSelection.rows(...)` / `.cells(...)` / `.columns(...)` | `MzRowSelectionChange`, `MzCellRangeChange` |
| `navigation` | `MzTableNavigation.rows(...)` / `.cells(...)` | `MzCursorChange`, `MzCursorPastEnd`, `MzCellActivate` |
| `editing` | `MzTableEditing(editorFor:, mode:, trigger:, selectAllOnEdit:, tabToEditable:, enterMove:, saving:, savingStyle:, savingPainter:, onEdit:, onFill:, onUndo:, onRedo:)` | `MzCellEditStart/Update/End`, `MzRowEditEnd`, `MzCellFill` |
| `clipboard` | `MzTableClipboard(onPaste:, onCut:, onClear:)` | Copy + `MzCellPaste`, `MzCellCut`, `MzCellClear` |
| `columnResizing` | `MzColumnResizing(onResize:)` | `MzColumnResizeEvent` (`applyTo`) |
| `columnReordering` | `MzColumnReordering(onReorder:)` | `MzColumnReorderEvent` (`applyTo`) |
| `columnHiding` | `MzColumnHiding(onChanged:)` | `MzColumnVisibilityChange`, `MzColumnMinimizeChange` |
| `pinning` | `MzTablePinning(leadingRowCount:, trailingRowCount:, budget:, onPinChanged:)` | `MzColumnPinChange` |
| `columnMenu` | `MzColumnMenu()` | Sort, filter, pin, hide, group |
| `grouping` | `MzTableGrouping(onExpansionChanged:, onGroupingChanged:)` | `MzExpansionChange`, `MzGroupingChange` |
| `tree` | `MzTableTree(column:, guides:, onExpansionChanged:)` | `MzExpansionChange`, `onGuideTap`, `onGuideHover` |
| `rowDetails` | `MzRowDetails(builder:, onExpansionChanged:)` | `MzExpansionChange` |
| `rowReordering` | `MzRowReordering(onReorder:)` | `MzRowReorderEvent` (`applyTo`) |
| `rowSwiping` | `MzRowSwiping(start:, end:)` | Start / end swipe actions |
| `gestures` | `MzTableGestures(onRowTap:, onCellTap:, ...)` | `MzRowTapDetails`, hover, double-tap |
| `style` | `MzTableStyle(row:, column:, cell:, painter:)` | Per-row / per-column `WidgetStateProperty` styling |
| `mergedCells` / `cellMarks` / `tooltips` / `placeholder` | `MzMergedCells`, `MzCellMarks`, `MzCellTooltips(interactive:, builder:)`, `MzTablePlaceholder` | Spans, corner notes, interactive hover popovers (`MzCellTooltipDetails`), empty states |

## Recipes

<details>
<summary><strong>🔽 Sortable table with pinned leading column &amp; cell navigation</strong></summary>

```dart
class OrdersTable extends StatefulWidget {
  const OrdersTable({required this.orders, super.key});
  final List<Order> orders;

  @override
  State<OrdersTable> createState() => _OrdersTableState();
}

class _OrdersTableState extends State<OrdersTable> {
  late final orderColumns = <MzColumnNode>[
    MzColumn(
      id: 'id',
      title: 'Order',
      pin: MzColumnPin.leading,
      text: (row) => '${_shown[row].id}',
    ),
    MzColumn(
      id: 'customer',
      title: 'Customer',
      text: (row) => _shown[row].customer,
    ),
  ];

  List<MzSortKey> _sort = const [];
  late List<Order> _shown = widget.orders;

  void _onSort(MzSortChange change) => setState(() {
    _sort = change.keys;
    _shown = [...widget.orders];
    if (_sort.firstOrNull case MzSortKey(columnId: 'customer', :final order)) {
      _shown.sort((a, b) => a.customer.compareTo(b.customer));
      if (order == MzSortOrder.descending) _shown = [..._shown.reversed];
    }
  });

  @override
  Widget build(BuildContext context) => MzTable.builder(
    rowCount: _shown.length,
    rowKey: (row) => _shown[row].id,
    // A sort makes a new list: the rows changed.
    dataVersion: _shown,
    columns: orderColumns,
    itemExtent: 36,
    sorting: MzTableSorting(sortKeys: _sort, onSort: _onSort),
    navigation: const MzTableNavigation.cells(),
  );
}
```

</details>

<details>
<summary><strong>📏 Auto-fit columns &amp; linked horizontal scrolling</strong></summary>

- Size any column to its content with `MzColumnWidth.fit()`. Painted text columns measure automatically; widget columns provide a `measure` hook:

```dart
final nameColumn = MzColumn(
  id: 'name',
  title: 'Name',
  width: const MzColumnWidth.fit(),
  measure: (measure, row) => 32 + measure.text(people[row].name),
  cellBuilder: (context, cell) => PersonBadge(people[cell.row]),
);
```

- Paint custom group or summary rows aligned to the table's columns with `MzTableRow.cells(plan: MzSliverTable.planOf(context), ...)`, and sync horizontal scrolling across stacked tables with `MzTableHorizontalScroll`.

</details>

<details>
<summary><strong>✏️ Custom input fields (<code>MzCellEditorHost</code>), edit triggers, saving indicators &amp; interactive tooltips</strong></summary>

- Host any custom input widget (such as a Material `TextField` or stepper) with full focus, `Enter`/`Tab`/`Escape`, outside-tap commit, and error-popover wiring via `MzCellEditorHost` and `MzCellEditorController` (the built-in `MzCellTextEditor` also supports full click-caret, drag-select, double-click word/number, triple-click select-all, and Shift+click selection out of the box).
- Paint editable cells as outlined or underlined input fields at rest with zero extra widgets using `MzCellStyle.inputField(...)` (or `mzCellStyleFromInputDecoration(context, decoration: ...)` from `package:mz_table/material.dart`) on `MzTableCellThemeData.editableCellStyle` / `editableCellInset`.
- Configure single-click editing (`MzEditTrigger.tap`), `selectAllOnEdit`, 10-key navigation (`tabToEditable`, `MzEnterMove`), built-in or custom async saving indicators (`MzCellSavingStyle` / `MzCellSavingPainter`), and interactive hover popovers (`MzCellTooltips(interactive: true, builder:)` receiving `MzCellTooltipDetails`):

```dart
Widget editablePeopleTable({
  required Map<Object, Set<Object>> savingCells,
  required ValueChanged<MzCellEditEvent> handleEdit,
  required void Function(Object? rowKey, Object columnId) retrySave,
}) => MzTableTheme.merge(
  data: MzTableThemeData(
    cellTheme: MzTableCellThemeData(
      editableCellStyle: MzCellStyle.inputField(
        borderColor: const Color(0xFFCBD5E1),
        hoverBorderColor: const Color(0xFF2563EB),
        borderRadius: const BorderRadius.all(Radius.circular(6)),
      ),
      editableCellInset: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    ),
  ),
  child: MzTable.builder(
    rowCount: people.length,
    rowKey: (row) => people[row].id,
    columns: [
      MzColumn(
        id: 'name',
        title: 'Name',
        text: (row) => people[row].name,
        editor: (context, cell, draft) => MzCellEditorHost(
          cell: cell,
          draft: draft,
          builder: (context, editor) => TextField(
            focusNode: editor.focusNode,
            controller: editor.textController,
            onSubmitted: (_) => editor.commit(),
            decoration: const InputDecoration(isDense: true),
          ),
        ),
      ),
    ],
    editing: MzTableEditing(
      trigger: MzEditTrigger.tap,
      selectAllOnEdit: true,
      tabToEditable: true,
      enterMove: MzEnterMove.down,
      saving: savingCells,
      savingStyle: MzCellSavingStyle.line,
      onEdit: handleEdit,
    ),
    tooltips: MzCellTooltips(
      interactive: true,
      waitDuration: const Duration(milliseconds: 120),
      builder: (context, details) {
        if (!details.isSaving && details.validation == null) return null;
        return DecoratedBox(
          decoration: const BoxDecoration(color: Color(0xFF1E293B)),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  details.isSaving ? 'Saving…' : details.validation!.message,
                ),
                GestureDetector(
                  onTap: () {
                    retrySave(details.rowKey, details.columnId);
                    details.dismiss();
                  },
                  child: const Text(' Retry'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  ),
);
```

</details>

<details>
<summary><strong>🎮 Imperative control with <code>MzTableController</code></strong></summary>

Pass an optional `MzTableController` to observe or drive table-owned UI state outside your data model:
- Listen individually to `cursor`, `range`, and active editor `draft`
- Scroll any cell into view with `revealCell(...)`
- Commit or cancel an active edit programmatically with `endEdit(...)`
- Pair companion panels (`MzColumnPanel`, `MzTableGroupPanel`) with the same `columns` list

</details>

## Opt-in Timeline & Gantt Column

Import `package:mz_table/timeline.dart` (and optionally `package:mz_table/timeline_material.dart` for `MzMaterialTimelineTheme` / `MzTimelineThemeExtension`) beside `package:mz_table/mz_table.dart` to render a virtualized Gantt/timeline column inside any `MzTable` or `MzSliverTable`. Core `package:mz_table/mz_table.dart` never imports timeline code, so non-timeline tables pay zero overhead.

- **Widgets & controller:** `MzTimeline`, `MzTimeline.column`, `MzTimelineController`, `MzTimelineHeader`, `MzTimelineWheelZoom`, `MzTimelineLinks`, `MzTimelineTheme`, `MzTimelineSemantics`
- **Capabilities:** zoom presets (`MzTimeZoom`) and smooth wheel/pinch/keyboard zoom, milestone and progress bars (`MzTimelineBar`), header lanes (`MzTimelineLane`, `MzTimelineSpan`), drag/resize/create/keyboard editing (`MzTimelineEditing`), dependency lines with conflict & critical-path styling (`MzTimelineLink`), WCAG AA contrast, RTL support, and lazy `MzSemanticsResolver` injection.

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

Widget timelineTable(
  List<({int id, String title, DateTime start, DateTime end})> tasks,
) => MzTimeline(
  start: DateTime(2026),
  end: DateTime(2026, 3, 31),
  child: MzTimelineWheelZoom(
    child: Builder(
      builder: (context) => MzTable.builder(
        rowCount: tasks.length,
        rowKey: (row) => tasks[row].id,
        itemExtent: 40,
        columns: [
          MzColumn(
            id: 'title',
            title: 'Task',
            pin: MzColumnPin.leading,
            text: (row) => tasks[row].title,
          ),
          MzTimeline.column(
            controller: MzTimeline.of(context),
            barOf: (row) => MzTimelineBar(
              start: tasks[row].start,
              end: tasks[row].end,
              label: tasks[row].title,
            ),
          ),
        ],
      ),
    ),
  ),
);
```

## Theming & Material Slots

- **Layered theme resolution:** Widget parameter (`MzTable.style`, `MzColumn.cellStyle`, `MzColumn.headerStyle`) → nearest `MzTableTheme` / `MzAnimatedTableTheme` (`MzTableTheme.merge`) → `MzTableThemeData.fromTokens(MzTableTokens)`.
- **Material defaults:** Import `package:mz_table/material.dart` for `MzMaterialTableSlots.defaults`, built-in Material editors, filter fields, menus, scrollbars, pagers, and `MzTableMaterialContextMenu`. It is built on `package:flutter/material.dart`; in an app on `package:material_ui`, put that package's `MaterialUiCompatibilityBridge` above it in `MaterialApp.builder` and a `Material` of `package:flutter/material.dart` around the tables.
- **Localization:** Built-in English strings via `MzTableLocalizations.of(context)`; supply a `LocalizationsDelegate` for additional locales.

## Example Gallery

`example/` is a full interactive gallery with one page per feature:

```sh
cd example && flutter run -d chrome
```

See [`example/FEATURES.md`](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_table/example/FEATURES.md) for the complete mapping of every public API to its live gallery page.

## Bundled AI Skills

`mz_table` ships three [Dart `skills` CLI](https://pub.dev/packages/skills) bundles under `skills/` for AI coding agents:

| Skill | Covers |
| --- | --- |
| **`mz-table-tables`** | `MzTable`, `MzSliverTable`, columns, pinning, sorting, filtering, selection, editing, clipboard, grouping, trees, and performance |
| **`mz-table-customization`** | `MzTableTokens`, `MzTableTheme`, `MzTableStyle`, `MzCellStyle`, `MzTableSlots`, custom cell painters, and localization |
| **`mz-table-timeline`** | Opt-in `package:mz_table/timeline.dart` & `package:mz_table/timeline_material.dart`: `MzTimeline`, `MzTimelineController`, `MzTimelineEditing`, `MzTimelineLinks`, `MzTimelineWheelZoom`, `MzTimelineSemantics`, and `MzMaterialTimelineTheme` |

```sh
dart pub global activate skills
dart pub global run skills get
```

## MZ Ecosystem

`mz_table` is part of the [MZ Packages](https://github.com/koiralapankaj7/mz) monorepo:

| Package | Role |
| --- | --- |
| [**mz_core**](https://pub.dev/packages/mz_core) | Pure-Dart notifications, event queues, disposal scopes, scheduling, memoization, undo history, and logging |
| [**mz_collection**](https://pub.dev/packages/mz_collection) | Pure-Dart collection state management (filter, sort, group, tree, selection, pagination) |
| [**mz_slivers**](https://pub.dev/packages/mz_slivers) | One lazy sliver for lists, grids, masonry, tree/thread guides, and nested pinned sections (powers `mz_table`) |
| [**mz_lints**](https://pub.dev/packages/mz_lints) | Custom Dart lint rules for Flutter apps |

## License

MIT — see [LICENSE](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_table/LICENSE).
