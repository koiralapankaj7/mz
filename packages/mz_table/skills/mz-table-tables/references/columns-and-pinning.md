# Columns, Column Features & Pinning

Columns are owned by your app (`List<MzColumnNode>`). Keep the list in a field
or state object rather than recreating columns on every build. When a user
resizes, reorders, pins, hides, minimizes, or folds a column group, apply the
reported End event back onto your list via `.applyTo(columns)`.

## 1. Defining Columns & Column Groups

`MzColumnNode` is a sealed hierarchy with two subtypes:

- **`MzColumn`**: leaf column.
  - Identity: `id` defaults to `title` (at least one must be provided unless
    using `MzColumn.rowNumber()`).
  - Painted cells (fast, zero widgets): `text: (row) => ...`, `richText: (row) => ...`,
    or `paint: (canvas, rect, row) => ...` (with optional `repaint: Listenable`).
  - Widget cells: `cellBuilder: (context, vicinity) => ...` (`MzColumnCellBuilder`,
    where `vicinity` is `MzTableVicinity(row:, column:, rowKey:)`). Set
    `addRepaintBoundaries: true` (default) for heavy cells. `drivesHeight`
    defaults to `null`, which resolves to `true` for every `cellBuilder` column
    — pass `drivesHeight: false` on fixed-height widget columns so they
    horizontally virtualize instead of mounting off-screen. Unlike painted
    `text`/`value` cells, `cellBuilder` widgets receive the raw cell box with
    no default padding or alignment unless `cellStyle` provides them.
  - Data & formatting: `value: (row) => ...` feeds clipboard, filtering,
    editing, and footer aggregates (`MzAggregate`: `.sum`, `.avg`, `.min`,
    `.max`, `.count`; `MzAggregateKind`); `format:` formats values to text;
    `parse:`, `validate:`, `editor:`, `filterKind:` configure editing and
    filtering.
  - Visuals & behavior: `numeric: true` aligns text and header to the end;
    `cellStyle:` / `headerStyle:` (`MzCellStyle`); `cellFormat: (row) => MzCellStyle?`;
    `divider: BorderSide?`; `actions: Set<MzColumnAction>` (default
    `MzColumnAction.defaults`: `resize`, `reorder`, `pin`, `hide`, `select`,
    `menu`; `MzColumnAction.minimize` is opt-in); `hidden`, `minimized`,
    `groupShow` (`MzColumnGroupShow`: `always`, `open`, `closed`); `spanRows` /
    `spanRowsWhen` (`MzRowSpanPredicate`); `tooltip`, `headerTooltip`,
    `overflowTooltip`, `noteOf`, `enabledOf`, `semanticsText`,
    `sortIconPosition`, `data`.
  - Built-in row-number column: `MzColumn.rowNumber(id: MzColumn.rowNumberId, start: 1, width: const MzColumnWidth.fixed(48), pin: MzColumnPin.leading, title: '#')`.
- **`MzColumnGroup`**: multi-level header band wrapping `children: List<MzColumnNode>`.
  - Supports `id`, `label`, `headerBuilder`, `collapsible: true`, and `expanded: true`.
  - Wire `MzTableHeader(onFoldChanged: (MzColumnFoldChange change) => setState(() => columns = change.applyTo(columns)))`
    so fold taps update `expanded` and toggle child visibility via `MzColumn.groupShow`.

## 2. Typed Columns (`MzColumnType`)

Pass `type:` on `MzColumn` to bundle formatting, parsing, filter input kind,
alignment, and an optional built-in editor (`editable: true`):

- `MzColumnType.number(value:, decimals:, format:, parse:, decimalSeparator: '.', groupSeparator: ',', editable: false, editorStyle:, validate:)`
- `MzColumnType.date(value:, format:, parse:, editable: false, editorStyle:, validate:, formatInEditor: false, firstDate:, lastDate:)`
- `MzColumnType.boolean(value:, checked: '\u2713', unchecked: '', editable: false, editorStyle:, validate:)`
- `MzColumnType.choice<V>(value:, options:, labelOf:, editable: false, editorStyle:, validate:)`
- Static helpers: `MzColumnType.parseNumber`, `MzColumnType.parseIsoDate`,
  `MzColumnType.isoDate`, `MzColumnType.parseBoolean`, `MzColumnType.parseChoice`.

## 3. Column Widths, Auto-Fit & `MzColumnPlan`

`MzColumnWidth` is a sealed class with six factory constructors:

| Constructor | Subclass | Behavior |
|---|---|---|
| `MzColumnWidth.fixed(px)` | `MzFixedColumnWidth` | Exact pixel width. |
| `MzColumnWidth.resizable(initial, {minExtent, maxExtent})` | `MzResizableColumnWidth` | Initial width clamped between `minExtent` and `maxExtent`; drag-resizable. |
| `MzColumnWidth.flex({flex: 1, minExtent, maxExtent})` | `MzFlexColumnWidth` | Shares remaining viewport width proportionally. |
| `MzColumnWidth.fraction(f)` | `MzFractionColumnWidth` | Fraction (`0 <= f <= 1`); for body columns this is a fraction of the **body region width** (viewport minus pinned widths), not full viewport width. |
| `MzColumnWidth.fit({initial: 80, sampleSize: 100, padding: 0, minExtent, maxExtent})` | `MzFitColumnWidth` | Measures painted text (or widget cells via `MzColumn.measure: (MzCellMeasure m, int row) => ...`, `MzCellMeasureCallback`) across `delegate.fitRows` or the first `sampleSize` rows. |
| `MzColumnWidth.span(parts)` | `MzSpanColumnWidth` | Sum of constituent `MzColumnWidth` parts (`resolve()`); asserts every part is `.fixed` or `.resizable` (no `.flex`, `.fraction`, `.fit`, or nested `.span`). |

`MzColumnPlan(columns, pinning:, fit:)` (`MzFitWidthOf`) solves visible leaf
columns and pinned regions into an `MzColumnSolution` (`solve(viewportWidth)`),
exposing `leadingIds`, `bodyIds`, `trailingIds`, `widthById`, `pinById`,
`budgetMinimizedIds`, `spanOf(id)`, `columnAt(x)`, and `bodyStartOf(id)`. Inside
a table, read the active plan via `MzSliverTable.planOf(context)` or
`MzSliverTable.maybePlanOf(context)`.

## 4. Resizing, Reordering, Hiding, Menu & Panel

- **`MzColumnResizing`**:
  - **Only resizes `MzColumnWidth.resizable` and `MzColumnWidth.fit` columns**:
    default `.flex()`, `.fixed(...)`, and `MzColumnType.*` defaults (which use
    `.fixed(...)`) show no resize handles unless given `.resizable(...)` or
    `.fit(...)`.
  - `onResize: (MzColumnResizeEvent)` receives `MzColumnResizeStart`,
    `MzColumnResizeUpdate`, and `MzColumnResizeEnd` (with `widths`, `reason`:
    `MzColumnResizeReason.drag` / `.fit` / `.keyboard` / `.restore` / `.semantics`,
    `cancelled`, `bodyFloor`, and `applyTo(columns)`).
  - `behavior:` (`MzResizeBehavior.normal`, `.pushAndPull`, `.chain`, `.cascade`),
    `vicinity:` (`MzResizeVicinity.column`, `.header`), `canResize`,
    `fitOnDoubleTap: true`, `keyboardStep: 16`, and `theme: MzColumnResizeThemeData(...)`.
- **`MzColumnReordering`**:
  - `onReorder: (MzColumnReorderEvent)` receives `MzColumnReorderStart`,
    `MzColumnReorderUpdate`, and `MzColumnReorderEnd` (`order`, `pin`, `from`,
    `to`, `cancelled`, `applyTo(columns)`).
  - `behavior:` (`MzColumnReorderBehavior.sameSection`, `.sameGroup`, `.all`).
  - Visual customization matching `MzRowReordering`: `sourceMode:`
    (`MzDragSourceMode.ghost` default, `.hidden`, `.original`),
    `displaceColumns:` (`true` live slide, `false` in-place drop indicator),
    `dropIndicator:` (`MzLineDropIndicator`, `MzHighlightDropIndicator`, or
    custom `MzDropIndicator`), `feedbackBuilder:` (`MzColumnDragDetails`), and
    `animationStyle:`.
- **`MzColumnHiding`**:
  - `onChanged: (MzColumnHidingChange)` receives `MzColumnVisibilityChange`
    (`visible`, `applyTo`) or `MzColumnMinimizeChange` (`minimized`, `applyTo`).
- **`MzColumnMenu`**:
  - `builder:` (`MzColumnMenuBuilder`, taking `MzColumnMenuRequest` and default
    `List<List<MzColumnMenuItem>>` sections) customizes menu items
    (`MzColumnMenuAction` values or `MzColumnMenuItem.custom`).
  - `filterDialog: true`, `checklist: MzValueChecklist(maxValues: 1000)`,
    `columnChooser: true` enable menu-driven filtering and column chooser dialogs.
- **`MzColumnPanel` & `showMzColumnPanel`**:
  - Standalone widget (or side sheet via `showMzColumnPanel(context:, builder:)`)
    taking your `columns:`, `hiding:`, `pinning:`, `reordering:`, `grouping:`,
    `onClose:`, and optional `builder:` (`MzColumnPanelBuilder` with
    `MzColumnPanelDetails`).

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

typedef Invoice = ({int id, String client, double total, DateTime due});

class InvoiceColumnsDemo extends StatefulWidget {
  const InvoiceColumnsDemo({required this.invoices, super.key});

  final List<Invoice> invoices;

  @override
  State<InvoiceColumnsDemo> createState() => _InvoiceColumnsDemoState();
}

class _InvoiceColumnsDemoState extends State<InvoiceColumnsDemo> {
  late List<MzColumnNode> _columns = [
    MzColumn.rowNumber(),
    MzColumn(
      id: 'client',
      title: 'Client',
      pin: MzColumnPin.leading,
      width: const MzColumnWidth.resizable(180, minExtent: 100),
      text: (row) => widget.invoices[row].client,
    ),
    MzColumnGroup(
      id: 'billing',
      label: 'Billing',
      collapsible: true,
      children: [
        MzColumn(
          id: 'total',
          title: 'Total',
          numeric: true,
          type: MzColumnType.number(
            value: (row) => widget.invoices[row].total,
            decimals: 2,
          ),
          width: const MzColumnWidth.fit(initial: 100),
        ),
        MzColumn(
          id: 'due',
          title: 'Due Date',
          groupShow: MzColumnGroupShow.open,
          type: MzColumnType.date(value: (row) => widget.invoices[row].due),
          width: const MzColumnWidth.fixed(120),
        ),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) => MzTable.builder(
    rowCount: widget.invoices.length,
    rowKey: (row) => widget.invoices[row].id,
    columns: _columns,
    header: MzTableHeader(
      onFoldChanged: (change) =>
          setState(() => _columns = change.applyTo(_columns)),
    ),
    columnResizing: MzColumnResizing(
      behavior: MzResizeBehavior.normal,
      onResize: (event) {
        if (event is MzColumnResizeEnd && !event.cancelled) {
          setState(() => _columns = event.applyTo(_columns));
        }
      },
    ),
    columnReordering: MzColumnReordering(
      onReorder: (event) {
        if (event is MzColumnReorderEnd && !event.cancelled) {
          setState(() => _columns = event.applyTo(_columns));
        }
      },
    ),
    columnHiding: MzColumnHiding(
      onChanged: (change) =>
          setState(() => _columns = change.applyTo(_columns)),
    ),
    columnMenu: const MzColumnMenu(columnChooser: true),
  );
}
```

## 5. Column & Row Pinning, `MzPinBudget` & `MzPinShadow`

- **Column pinning (`MzColumn.pin` -> `MzColumnPin`)**:
  - `MzColumnPin.none` — scrolls with body.
  - `MzColumnPin.leading` / `MzColumnPin.trailing` — permanently pinned at start/end.
  - `MzColumnPin.leadingWhenScrolledPast` / `MzColumnPin.trailingWhenScrolledPast` —
    scrolls naturally until it reaches the edge, then sticks.
  - `MzColumnPin.leadingScrollArea` / `MzColumnPin.trailingScrollArea` — grouped
    into an independently scrollable pinned pane bounded by
    `MzTablePinning.leadingExtent` / `trailingExtent` (`MzPinExtent`) and fit
    mode `MzScrollAreaFit.content` / `.extent`.
- **Row pinning (`MzTablePinning`)**:
  - `leadingRowCount` / `trailingRowCount` pin top/bottom rows of the delegate.
    The column header, its filter row and the leading rows pin together, as long
    as they leave some of the viewport free for the other rows.
  - `rowPin: (index) => MzRowPin?` (`MzRowPinBuilder`) returns `MzRowPin.none`,
    `MzRowPin.leading(level:)`, or `MzRowPin.trailing(level:)` for arbitrary rows.
  - `onPinChanged: (MzColumnPinChange change)` reports user pin changes; call
    `change.applyTo(columns)`.
- **Narrow-viewport protection (`MzPinBudget`)**:
  - Limits pinned width via `maxLeading`, `maxTrailing`, and `minBody` using
    `MzPinExtent.pixels(px)`, `MzPinExtent.fraction(f)`, or
    `MzPinExtent.resolveWith((viewportWidth) => ...)`.
  - `order:` (`MzPinReleaseOrder.trailingFirst()`, `.leadingFirst()`,
    `.priority(ids, then:)`, or `.custom(MzPinReleasePicker)`) decides which
    pinned columns yield first; `minimizeFirst: true` shrinks columns to
    `MzTablePinning.minimizedExtent` before unpinning (**only** for columns
    whose `MzColumn.actions` include `MzColumnAction.minimize`, which is not in
    `MzColumnAction.defaults`); `keepOutermost: true` keeps the outermost pin;
    `collapsibleBody` / `bodyFloor` tune extreme narrow widths.
- **Shadows (`MzTablePinThemeData` & `MzPinShadow`)**:
  - Configure `pinTheme: MzTablePinThemeData(shadow: MzPinShadow(...), fill:, minimizedFill:)`
    in `MzTableThemeData`.
  - `MzPinShadow` supports `visibility:` (`MzPinShadowVisibility.scrolledUnder`,
    `.scrollable`, `.always`), `width`, `appearDistance`, `leading`, `trailing`,
    `scrollArea`, `MzPinShadow.none`, and custom `painter:` (a
    `MzPinShadowPainter`) receiving `MzPinShadowSide`.

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

Widget buildBudgetPinnedTable(
  List<MzColumnNode> columns,
  int rowCount,
  ValueChanged<MzColumnPinChange> onPinChanged,
) => MzTable.builder(
  rowCount: rowCount,
  columns: columns,
  pinning: MzTablePinning(
    leadingRowCount: 1,
    trailingRowCount: 1,
    minimizedExtent: 36,
    budget: const MzPinBudget(
      maxLeading: MzPinExtent.fraction(0.45),
      minBody: MzPinExtent.pixels(160),
      minimizeFirst: true,
      order: MzPinReleaseOrder.leadingFirst(),
    ),
    onPinChanged: onPinChanged,
  ),
);
```
