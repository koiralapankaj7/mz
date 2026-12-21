# Custom Painters, Cell Marks, Custom Rows/Headers & `extension.dart`

## 1. Per-Row, Per-Column & Per-Cell Styling (`MzTableStyle` & `MzTableState`)

Use `MzTableStyle(row:, column:, cell:, painter:)` to style data rows, columns,
and cells dynamically over `MzTableThemeData`:

- **`MzRowStyle` (`MzRowStyleBuilder`)**: `decoration`, `overlay`, `textStyle`,
  `cursor`, `padding`, `onEnter`, `onExit`, `enabled`, `highlighted`.
- **`MzRowDecoration`**: `color`, `gradient`, `border`, `borderRadius`,
  `blendMode`, and `scope:` (`MzRowDecorationScope`:
  `MzRowDecorationScope.full()` / `MzScopeFull`,
  `MzRowDecorationScope.bodyOnly()` / `MzScopeBodyOnly`, or
  `MzRowDecorationScope.cellRange(start:, end:)` / `MzScopeCellRange`).
- **`MzColumnStyle` (`MzColumnStyleBuilder`)**: `decoration`, `highlighted`,
  `onEnter`, `onExit`.
- **`MzCellStyle` (`MzCellStyleBuilder`)**: `WidgetStateProperty` fields for
  `background`, `border`, `textStyle`, `cursor` plus `gradient`, `borderRadius`,
  `padding`, `alignment` (convenience `MzCellStyle.from(...)`, plus
  `MzCellStyle.inputField(fillColor:, hoverFillColor:, borderColor:, hoverBorderColor:, borderRadius:, borderWidth:, cursor:)`
  for canvas-painted editable-cell input boxes via
  `MzTableCellThemeData.{editableCellStyle, editableCellInset}`).
- **`MzTableState` & `MzTableStates`**: table-specific `WidgetStatesConstraint`
  values (`highlighted`, `editing`, `dirty`, `columnHighlighted`, `rowHovered`)
  combinable with Flutter `WidgetState` via `&`, `|`, and `~` inside
  `WidgetStateProperty.fromMap`.

## 2. Custom Cell Painting (`MzCellPainter`, `MzColumn.paint`, `MzCellPaints`)

Two Canvas hooks avoid building per-cell widgets:

1. **Per-column**: `MzColumn(paint: (Canvas canvas, Rect rect, int row) { ... }, repaint: listenable, measure: (MzCellMeasure m, int row) => ...)` (`MzCellPaintCallback`, `MzCellMeasureCallback`).
   - Built-in helper: `MzCellPaints.progress((row) => fraction, color:, track:, thickness:, padding:, textDirection:)`.
2. **Table-wide**: `MzTableStyle(painter: (Canvas canvas, Rect rect, MzCellPaintDetails details) => bool)` (`MzCellPainter`).
   - `MzCellPaintDetails` carries pre-resolved `row`, `column`, `states`,
     `textDirection`, `textScaler`, and `textStyle`.
   - Return `true` to replace `MzColumn.text`, or `false` to paint behind it.

## 3. Zero-Rebuild Live Cell Marks (`MzCellMarks`)

Extend `MzCellMarks` with `ChangeNotifier` (`class MyMarks extends MzCellMarks
with ChangeNotifier`) and pass to `cellMarks:` on `MzTable` / `MzSliverTable`.
**Requires `rowKey` on the delegate/builder** (without `rowKey`, `marksKey` is
`null` and marks are never queried). Extending `MzCellMarks` (instead of
`implements`) inherits `spanOf`, `matchStyle`, `currentMatchStyle`, and default
no-op overrides. Rows listen directly and relayout/repaint only affected rows
without widget rebuilds:

- `Set<Object> get markedColumns` — columns queried for marks (others skipped).
- `Iterable<Object>? get changedRowKeys` — narrow relayout to changed row keys.
- `MzCellStyle? formatAt(Object rowKey, Object columnId)` — conditional formatting.
- `List<MzTextMark>? textMarksAt(Object rowKey, Object columnId)` — search-match
  highlights (`MzTextMark(start, end, current:)`, styled with `matchStyle` /
  `currentMatchStyle` via inherited `spanOf`).
- `bool flashesAt(Object rowKey, Object columnId)` — triggers flash fade on notify.
- `bool isDirtyAt(Object rowKey, Object columnId)` — marks unsaved dirty cells.
- `bool isSavingAt(Object rowKey, Object columnId)` — drives zero-rebuild async
  saving indicators (`MzCellSavingStyle` / `MzCellSavingPainter`).
- `MzCellIcon? iconAt(Object rowKey, Object columnId)` — leading glyph.
- `MzCellBar? barAt(Object rowKey, Object columnId)` — proportional background bar.

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

class SearchCellMarks extends MzCellMarks with ChangeNotifier {
  SearchCellMarks({required this.markedColumns});

  @override
  final Set<Object> markedColumns;

  final Map<(Object, Object), List<MzTextMark>> _matches = {};
  final Set<(Object, Object)> _flashing = {};
  Set<Object>? _changed;

  void setMatches(Object rowKey, Object columnId, List<MzTextMark> marks) {
    _matches[(rowKey, columnId)] = marks;
    _flashing
      ..clear()
      ..add((rowKey, columnId));
    _changed = {rowKey};
    notifyListeners();
  }

  @override
  Iterable<Object>? get changedRowKeys => _changed;

  @override
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) =>
      _matches[(rowKey, columnId)];

  @override
  bool flashesAt(Object rowKey, Object columnId) =>
      _flashing.contains((rowKey, columnId));
}
```

## 4. Merged Cells & Cell Tooltips

- **`MzMergedCells(columnSpan: (row, col) => int, mergesDown: (row, col) => bool)`**:
  spans a cell across following columns (stops at pin-region boundaries) or
  merges downward across consecutive rows.
- **`MzColumn.spanRows` / `spanRowsWhen`**: vertical row spanning for adjacent
  equal values (or custom `MzRowSpanPredicate(int a, int b)`). Control merged
  label placement via `MzTableCellThemeData.rowSpanAlignment`
  (`MzRowSpanAlignment.sticky` default, `.center`, or `.top`).
- **`MzCellTooltips(waitDuration: Duration(milliseconds: 200), overflow: false, interactive: false, exitDuration: Duration(milliseconds: 180), builder: MzCellTooltipBuilder)`**:
  shows tooltips for validation errors, saving status, `MzColumn.tooltip`,
  `MzColumn.headerTooltip`, `MzColumn.noteOf`, and truncated painted cells when
  `overflow: true` (or `MzColumn.overflowTooltip: true`).
  - Supply `builder: (context, MzCellTooltipDetails details) => ...` to render
    custom status cards (reading `row`, `rowKey`, `columnId`, `message`,
    `validation`, `isSaving`, `isDirty`, `isCut`, and calling `details.dismiss()`);
    return `null` to suppress the tooltip for clean cells.
  - Set `interactive: true` so the pointer can travel from the cell onto the
    popover within `exitDuration` to click action buttons (such as Retry or
    Revert).

## 5. Custom Rows (`MzTableRow`) & Custom Headers (`MzTableHeader`)

- **`MzTableRow`**:
  - `MzTableRow.cells(plan: MzSliverTable.planOf(context), cellText:, cellBuilder:, cellFormat:, columnSpan:, semanticsLabel:, cellSemantics: (col) => MzCellSemantics(...), height:, autoHeight:, decoration:)`:
    paints a group row, footer row, or custom special row aligned to every
    column's width, pin region, and horizontal scroll offset.
  - `MzTableRow(plan:, index:, rowKey:, height:)` and `MzTableRow.header(plan:, height:, decoration:)`
    render standalone data/header rows outside a table (sync with
    `MzTableHorizontalScroll`).
- **`MzTableHeader`**:
  - `partsBuilder: MzHeaderPartsBuilder` receives `MzHeaderCellParts` (`column`,
    `label`, `sortOrder`, `sortIndex`, `filtered`, `sortIcon`, `filterIcon`,
    `menuButton`, `menuShown`, `sortIconPosition`, `padding`, `alignment`) —
    call `parts.copyWith(...).arrange(showMenuButton: ...)` to keep standard
    layout while swapping individual pieces.
  - `cellBuilder: MzHeaderCellBuilder` replaces a leaf header cell completely;
    `groupCellBuilder: MzHeaderGroupCellBuilder` replaces a column group band
    cell (configure band layout via `MzTableHeaderCellThemeData.bandLayout`:
    `MzBandLayout.levels` or `MzBandLayout.spanned`).
  - Style header labels per state with `MzHeaderLabelStyle` (`sorted`,
    `filtered`, `hovered`, `focused`; resolved against `MzHeaderCellState`).

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

Widget buildGroupedSummaryRow(
  BuildContext context,
  int index,
  MzTableGroup group,
) => MzTableRow.cells(
  plan: MzSliverTable.planOf(context),
  columnSpan: (column) => column.id == 'name' ? 2 : 1,
  cellText: (column) => switch (column.id) {
    'name' => '${group.value} (${group.count})',
    'amount' => '${group.aggregates['amount'] ?? ''}',
    _ => null,
  },
  cellSemantics: (column) => column.id == 'name'
      ? MzCellSemantics(selected: group.selected ?? false)
      : null,
);

MzTableHeader buildCustomHeader() => MzTableHeader(
  autoHeight: true,
  partsBuilder: (context, parts) => parts
      .copyWith(
        label: Text(
          parts.column.label.toUpperCase(),
          overflow: TextOverflow.ellipsis,
        ),
      )
      .arrange(showMenuButton: parts.menuShown),
);
```

## 6. Low-Level Extensions (`package:mz_table/extension.dart`)

Import `package:mz_table/extension.dart` when authoring a companion package or
advanced overlay (such as Gantt dependency lines in
`package:mz_table/timeline.dart`):

- **`MzTextCache` & `MzCachedParagraph`**:
  - Obtain the table's shared LRU paragraph cache via `MzTextCache.maybeOf(context)`.
  - Lay out single-line or bounded text/rich spans with `cache.paragraph(...)`
    or `cache.span(...)`.
  - Paint with `cached.paint(canvas, offset)` (automatically handles RTL
    `start`, `width`, `height`, `baseline`, `exceeded`, `boxed`).
  - Lifecycle: call `cached.discard()` for immediate one-shot paint, or pair
    `cached.retain()` with `cached.release()` when storing across frames.
- **`MzTableForeground`**:
  - Inside a render object built by `MzSliverTable.foregroundBuilder` /
    `MzTable.foregroundBuilder`, call `MzTableForeground.maybeOf(this)` during
    layout or paint.
  - Read `foreground.leadingRows` and `foreground.rowY(index, top)` to position
    cross-row connectors accurately as rows scroll and pin.
- **`mzTableCursorRowOf(context)`**:
  - Returns the live row index of the table's keyboard cursor (resolved by row
    key, with `handsFocusOn` stand-in support) without establishing an
    inherited dependency.

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/extension.dart';

class RowConnectorOverlay extends LeafRenderObjectWidget {
  const RowConnectorOverlay({
    required this.fromRow,
    required this.toRow,
    required this.rowExtent,
    super.key,
  });

  final int fromRow;
  final int toRow;
  final double rowExtent;

  @override
  RenderRowConnector createRenderObject(BuildContext context) =>
      RenderRowConnector(
        fromRow: fromRow,
        toRow: toRow,
        rowExtent: rowExtent,
        cache: MzTextCache.maybeOf(context),
        textDirection: Directionality.of(context),
        scaler: MediaQuery.textScalerOf(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderRowConnector renderObject,
  ) {
    renderObject
      ..fromRow = fromRow
      ..toRow = toRow
      ..rowExtent = rowExtent
      ..cache = MzTextCache.maybeOf(context)
      ..textDirection = Directionality.of(context)
      ..scaler = MediaQuery.textScalerOf(context);
  }
}

class RenderRowConnector extends RenderBox {
  RenderRowConnector({
    required this.fromRow,
    required this.toRow,
    required this.rowExtent,
    required this.cache,
    required this.textDirection,
    required this.scaler,
  });

  int fromRow;
  int toRow;
  double rowExtent;
  MzTextCache? cache;
  TextDirection textDirection;
  TextScaler scaler;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    final fg = MzTableForeground.maybeOf(this);
    if (fg == null) return;
    final y1 = fg.rowY(fromRow, fromRow * rowExtent) + rowExtent / 2;
    final y2 = fg.rowY(toRow, toRow * rowExtent) + rowExtent / 2;
    final paint = Paint()
      ..color = const Color(0xFF1565C0)
      ..strokeWidth = 2;
    context.canvas.drawLine(
      offset + Offset(24, y1),
      offset + Offset(24, y2),
      paint,
    );
    if (cache case final c?) {
      c.paragraph(
          'link',
          const TextStyle(fontSize: 11, color: Color(0xFF1565C0)),
          textDirection,
          scaler,
        )
        ..paint(context.canvas, offset + Offset(30, (y1 + y2) / 2))
        ..discard();
    }
  }
}

int? activeCursorRow(BuildContext context) => mzTableCursorRowOf(context);
```
