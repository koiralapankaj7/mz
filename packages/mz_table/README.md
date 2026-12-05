# mz_table

[![pub package](https://img.shields.io/pub/v/mz_table.svg)](https://pub.dev/packages/mz_table)
[![CI](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml/badge.svg)](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml)
[![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_table)](https://codecov.io/gh/koiralapankaj7/mz)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)

![mz_table live demo showing pinned columns, smooth scroll, sorting, cell range selection, and inline editing](doc/screenshots/playground_demo.webp)

A virtualized data table for Flutter with two widgets on one engine:
`MzTable` (a box that scrolls itself) and `MzSliverTable` (a sliver for
your own `CustomScrollView`, like `SliverList` under `ListView`). Rows are
laid out lazily and columns outside the viewport are left out
(`MzTablePerformance.columnCacheExtent`), so 100,000 rows and hundreds of
columns scroll at frame rate. Cells paint their text (`MzColumn.text`) or
build a widget (`MzColumn.cellBuilder`, each in a repaint boundary of its
own unless the column turns `addRepaintBoundaries` off). Painted text is
laid out and drawn as Flutter's `Text` draws it, with `dart:ui`
paragraphs.

The table is stateless about its data, as `ListView.builder` is: it knows
rows by index, and a column reads the row it paints by that index. It
never sorts, filters, groups or totals the rows: the app (or
collection_view) owns the data and hands the table its rows.

## Installation

```sh
flutter pub add mz_table
```

```dart
import 'package:mz_table/mz_table.dart';
```

## The smallest table

```dart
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

Keep the columns in a field or in your state: new column objects make the
table read them again.

The columns are yours, as a `TextField`'s text is its controller's: the
table shows only `columns:`, widths, order, pins, `MzColumn.hidden`,
`MzColumn.minimized` and `MzColumnGroup.expanded` included. A resize, move,
pin, hide or fold the user makes reports an event; while a drag goes on
the table shows a live preview, and at its End you apply the event to your
list (`setState(() => columns = event.applyTo(columns))`). An End you do
not apply puts the column back. A feature whose callback is not set shows
no handle or menu entry, since nothing it did could last.

## Rows

- `MzTable.builder(rowCount:, rowKey:, indexOfRowKey:, dataVersion:)`: rows
  by index. Every build of the table reads the rows on screen again, as
  `ListView.builder` builds its visible children, and shows what changed;
  nothing you pass can make it skip them. The rows held in the cache area
  around the screen are built rows too, as a `ListView`'s are: they read
  their cells as they build, from the first frame on. An app that
  must keep every frame within 16.67 ms, with rows of heavy widget cells,
  sets `mountOverFrames: true`: the rows on screen (of a declared
  `itemExtent`) then mount over the first `MzSliverTable.mountFrames`
  frames, top first, instead of all in the first.
  `dataVersion` is optional: while
  it holds (with the same `rowCount`), a new delegate spares the pass over
  the whole list (row places by key, kinds, heights), so move it whenever
  the order, kinds or heights change (the list the rows come from, or a
  counter your data bumps). Without one the table makes that pass for each
  new delegate.
- `MzTable(delegate:)`: an `MzTableDelegate` (or `MzTableBuilderDelegate`)
  for a live source, with `rowKindAt` for group rows, group footers and
  custom rows, row keys (`rowKey`, `indexOfRowKey`) the table follows
  across changes, and an optional `dataVersion` as above. A `Listenable`
  delegate that notifies builds the table, as a `DataTableSource` does.

A row is its key: the focused and active cell, an open edit, its staged
values, its validation results and the selection follow the key when rows
move, when the app writes a row as a new object, and when two rows hold
equal items. An editable table (`editing:`) needs a key on every row and
asserts it, as `ReorderableListView` does for its children. Without keys a
row is known by its index, as `ListView` keeps an unkeyed child's state.

`MzSliverTable` takes the same two forms.

## Features: one settings object each

Every optional feature is one parameter holding a small settings object;
null means off and costs nothing.

| Parameter | Settings | Reports |
|---|---|---|
| `sorting` | `MzTableSorting(sortKeys:, onSort:)` | `onSort(MzSortChange)` |
| `filtering` | `MzTableFiltering(onChanged:)` (filter row, column menu boxes) | `onChanged(MzFilterChange)` |
| `selection` | `MzTableSelection.rows(selected:, onChanged:)`, `.cells(range:, columns:, onRangeChanged:)`, `.columns()` | `MzRowSelectionChange`, `MzCellRangeChange` |
| `navigation` | `MzTableNavigation.rows(onCursorChanged:)` / `.cells()` | `MzCursorChange`, `MzCursorPastEnd`, `MzCellActivate` |
| `editing` | `MzTableEditing(editorFor:, mode:, onEdit:, onFill:, onUndo:, onRedo:, ...)` | `MzCellEditStart`, `Update`, `End`, `MzRowEditEnd`, `MzCellFill` |
| `clipboard` | `MzTableClipboard(onPaste:, onCut:, onClear:)` | copy; `MzCellPaste`, `MzCellCut`, `MzCellClear` |
| `columnResizing` | `MzColumnResizing(onResize:)` | `MzColumnResizeEvent` (Start, Update, End; keys and fits report End only) |
| `columnReordering` | `MzColumnReordering(onReorder:)` | `MzColumnReorderEvent` |
| `columnHiding` | `MzColumnHiding(onChanged:)` | `MzColumnVisibilityChange`, `MzColumnMinimizeChange` |
| `pinning` | `MzTablePinning(leadingRowCount:, trailingRowCount:, budget:, onPinChanged:, ...)` (columns pin through `MzColumn.pin`) | `MzColumnPinChange` |
| `columnMenu` | `MzColumnMenu()` | sort, filter, pin, hide, group |
| `grouping` | `MzTableGrouping(onExpansionChanged:, onGroupingChanged:, ...)` (pinned group rows, footers, decoration) | `MzExpansionChange`, `MzGroupingChange` |
| `tree` | `MzTableTree(column:, onExpansionChanged:)` | `MzExpansionChange` |
| `rowDetails` | `MzRowDetails(builder:, onExpansionChanged:)` | `MzExpansionChange` |
| `rowReordering` | `MzRowReordering(onReorder:)` | `MzRowReorderEvent` (Start, Update, End with its `MzRowMove` and `applyTo`) |
| `rowSwiping` | `MzRowSwiping(start:, end:)` | the action's callback |
| `gestures` | `MzTableGestures(onRowTap:, onCellTap:, ...)` | taps, hover (`MzRowTapDetails`: the row's index and key) |
| `mergedCells`, `cellMarks`, `tooltips`, `placeholder` | `MzMergedCells`, `MzCellMarks`, `MzCellTooltips`, `MzTablePlaceholder` | |
| `style` | `MzTableStyle(row:, column:, cell:, painter:)`: an `MzRowStyle` per row and an `MzColumnStyle` per column, their looks `WidgetStateProperty`s over the theme's | |
| `contextMenuBuilder` | a builder, as on `TextField` | the menu's callbacks |

```dart
class Order {
  const Order(this.id, this.customer);
  final int id;
  final String customer;
}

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

The table shows the sort keys it is given; the app sorts the orders by them.

Pinning has one model and one word. A column pins through its `pin`
(`MzColumnPin`): at the leading or trailing edge, pinned once scrolled past
(`leadingWhenScrolledPast`), or in a pinned scroll area that scrolls on its
own when its columns do not fit (`leadingScrollArea`). The table's
`pinning: MzTablePinning(...)` pins the top and bottom rows and limits the
room pinned columns take (`budget:`, which releases or minimizes the ones
that do not fit a narrow table). The header is a pinned row of the same
scroll view (`header: MzTableHeader(...)`, on by default), and the look
comes from `MzTableTheme` around the table.

An optional `MzTableController` holds what the table keeps between
builds that is not the app's data: the keyboard cursor (`cursor`), the
selected cell ranges (`range`) and the open editor's draft (`draft`),
each a listenable of its own; `revealCell` scrolls a cell into view and
`endEdit` ends the open edit from code. Without one the table makes its
own. Widgets beside the table (`MzColumnPanel`, `MzTableGroupPanel`) take
the app's `columns:` as the table does.

A column sized `MzColumnWidth.fit()` takes the width of its widest cell,
measured from the rows' data as the table builds (the delegate's
`fitRows`, else the first rows): a painted column by its text, a column of
widget cells by its `measure` hook,
`measure: (measure, row) => 32 + measure.text(people[row].name)`.
A fit by the user (a double tap on a resize handle, the column menu's
auto-fit) measures the rows on screen and the delegate's `fitRows`, never
every row.

Every settings object mixes in `Diagnosticable`, so the widget inspector
and `debugDumpApp` show what a table was given: `MzTable` lists each
settings object it holds with its values, and callbacks show as there or
not (`has onSort`). Values a feature shows (`MzSelectedRows`,
`MzSortKey`) describe themselves through `toString`. The package's
`lib_diagnostics_test` keeps new widgets and settings to this rule.

## Rows of your own

A group row, a custom row or a summary row can paint in the table's
columns: `MzTableRow.cells(plan: MzSliverTable.planOf(context), ...)`
gives each column a text (`cellText`), a look (`cellFormat`) or a widget
(`cellBuilder`), spans (`columnSpan`) included, and follows the columns'
widths, pins and order as the data rows do. Tables side by side scroll
sideways together under one `MzTableHorizontalScroll`.

## Material

mz_table's core rendering engine stays on Flutter's widgets layer and
`mz_slivers`, while its design tokens (`MzTableTokens`) and optional Material
defaults (`package:mz_table/material.dart`) use the standalone `material_ui`
and `cupertino_ui` packages. Material defaults (the cell editors, filter
fields, menus, scrollbar, pager and the row context menu
`MzTableMaterialContextMenu`) are in `package:mz_table/material.dart`:

```dart
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
```

## With collection_view

collection_view composes this table with mz_collection's data (sort,
filter, group, selection and paging over a `CollectionController`), so
an app over a collection writes none of the callbacks.

## Timeline

A timeline (Gantt) column is the package mz_timeline
(`package:mz_timeline/mz_timeline.dart`), built on this package's public
API.

## Theming and localization

The look resolves most specific first: the widget's own parameter
(`MzTable.style`, `MzColumn.cellStyle`, ...), then the nearest
`MzTableTheme` (`MzTableTheme.merge` adds to the one in scope), then
`MzTableThemeData.fromTokens` of the `MzTableTokens` in scope. Each look
has one place: a column's cells and header cell take `MzColumn.cellStyle`
and `MzColumn.headerStyle` (`MzCellStyle`: text style by state,
alignment, padding, fill, border); data rows take the theme's
`dataRowHeight`, `rowDecoration` (its no-state value is the rows' base),
`rowTextStyle` and `cellStyle`.
`MzTableSlots` replaces built-in UI (menus, pickers, tooltips, filter
inputs, side sheet, group chips); `MzMaterialTableSlots.defaults` in
`material.dart` gives them Material's look.

Built-in strings come from `MzTableLocalizations.of(context)` (English
without a delegate); add a `LocalizationsDelegate` of it for other
languages.

## Example gallery

`example/` is an interactive gallery with one page per feature:

```sh
cd packages/mz_table/example
flutter run -d chrome
```

`example/FEATURES.md` maps each public name to the pages that use it.
