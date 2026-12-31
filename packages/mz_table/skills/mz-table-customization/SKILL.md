---
name: mz-table-customization
description: >-
  Use when customizing rendering, editors, rows, headers, chrome, or low-level
  extension points in package:mz_table: custom cell painting (MzCellPainter,
  MzColumn.paint, MzCellPaints, MzTableStyle, MzTableState, MzTableStates),
  zero-rebuild live cell marks (MzCellMarks, MzTextMark, MzCellIcon,
  MzCellBar), merged cells and tooltips (MzMergedCells, MzCellTooltips),
  custom inline cell editors (MzCellEditorBuilder, MzEditDraft,
  MzCommitEditIntent, MzCancelEditIntent, MzDeferredEditor,
  MzCellEditorStyle), custom group/summary rows and headers (MzTableRow.cells,
  MzHeaderPartsBuilder, MzHeaderCellParts), replacing built-in UI chrome via
  MzTableSlots and MzMaterialTableSlots.decoratedEditors, or building table
  extensions on package:mz_table/extension.dart (MzTextCache,
  MzCachedParagraph, MzTableForeground, mzTableCursorRowOf).
---

# Customizing `mz_table` — Painters, Editors, Rows, Slots & Extensions

Import `package:mz_table/mz_table.dart` for app-level customization,
`package:mz_table/material.dart` for Material editor/slot overrides, and
`package:mz_table/extension.dart` for low-level extensions (such as Gantt
timelines or cross-row overlays) that share the table's text cache, foreground
layer, and cursor lookup. For general table setup, columns & pinning, built-in
features, theming, and the complete 325-symbol API cheatsheet, use companion
skill **`mz-table-tables`**.

## Quick Decision Guide (Pick the Lightest Extension Point)

| Customization Need | Lightest Hook | Deep Guide |
|---|---|---|
| Per-column, per-row, or resting editable-cell input styling (`hovered`, `dirty`, `editing`, `highlighted`) | `MzColumn.cellStyle` / `cellFormat`, `MzCellStyle.inputField` on `MzTableCellThemeData.editableCellStyle`, `MzTableStyle(row:, column:, cell:)` + `MzTableState` | [`references/custom-painters-and-rows.md`](references/custom-painters-and-rows.md) |
| Live find-match highlights, saving indicators, data bars, leading icons, or flash animations without rebuilding rows | `MzCellMarks` (`MzTextMark`, `MzCellIcon`, `MzCellBar`, `isSavingAt`) | [`references/custom-painters-and-rows.md`](references/custom-painters-and-rows.md) |
| Custom Canvas visuals without widgets (bars, sparklines, status dots, badges) | `MzColumn.paint` (`MzCellPaints.progress`) or `MzTableStyle.painter` (`MzCellPainter`) | [`references/custom-painters-and-rows.md`](references/custom-painters-and-rows.md) |
| Horizontal/vertical cell merging or interactive hover tooltips/popovers | `MzMergedCells`, `MzColumn.spanRows` / `spanRowsWhen`, `MzCellTooltips(interactive:, builder: MzCellTooltipBuilder)` + `MzCellTooltipDetails` | [`references/custom-painters-and-rows.md`](references/custom-painters-and-rows.md) |
| Custom group rows, summary rows, or headers aligned to table columns | `MzTableRow.cells(plan: MzSliverTable.planOf(context), ...)` and `MzTableHeader(partsBuilder: / cellBuilder:)` | [`references/custom-painters-and-rows.md`](references/custom-painters-and-rows.md) |
| Styling built-in editors or customizing Material `InputDecoration` | `MzCellEditorStyle` / `MzCellEditorThemeData` / `MzMaterialTableSlots.decoratedEditors` | [`references/custom-editors-and-slots.md`](references/custom-editors-and-slots.md) |
| Hosting any caller-owned input widget (`TextField`, stepper, chip picker) with auto focus/keys/validation | `MzCellEditorHost` + `MzCellEditorController` (`MzCellEditorHostBuilder`) | [`references/custom-editors-and-slots.md`](references/custom-editors-and-slots.md) |
| Low-level custom inline cell editor without `MzCellEditorHost` | `MzCellEditorBuilder` + `MzEditDraft` + `MzCommitEditIntent` / `MzCancelEditIntent` | [`references/custom-editors-and-slots.md`](references/custom-editors-and-slots.md) |
| Lazy focus-on-demand editor inside a widget cell outside `MzTableEditing` | `MzDeferredEditor` | [`references/custom-editors-and-slots.md`](references/custom-editors-and-slots.md) |
| Replacing built-in menus, dialogs, filter boxes, date/choice pickers, tooltips, chips, or scrollbars | `MzTableSlots` / `MzTableSlots.merge` | [`references/custom-editors-and-slots.md`](references/custom-editors-and-slots.md) |
| Cross-row overlays, shared paragraph cache, or live cursor-row lookup | `package:mz_table/extension.dart` (`MzTextCache`, `MzCachedParagraph`, `MzTableForeground`, `mzTableCursorRowOf`) | [`references/custom-painters-and-rows.md`](references/custom-painters-and-rows.md) |

## 10 Golden Rules & Pitfalls ("Never Do This")

1. **Prefer Canvas painters over `cellBuilder` for visual-only cells**:
   `MzTableStyle.painter` (`MzCellPainter`) and `MzColumn.paint` run directly
   inside the row's render pass with zero widgets per cell. Return `false` from
   `MzCellPainter` to paint *under* the column's text (e.g., data bars), or
   `true` to replace the column's text completely.
2. **Pass `MzColumn.repaint` for animated or externally driven Canvas cells**:
   a table row only repaints when its state or style changes; pass a
   `Listenable` (such as an `AnimationController` or `ChangeNotifier`) to
   `MzColumn.repaint` so Canvas cells repaint without rebuilding widgets.
3. **Always provide `MzColumn.measure` on `MzColumnWidth.fit()` widget or
   Canvas columns**: auto-fit measures `MzColumn.text` automatically, but for
   `cellBuilder` or `paint` columns you must return pixel width via
   `measure: (MzCellMeasure m, int row) => 24 + m.text(...)`.
4. **Always use `MzCellMarks.changedRowKeys` for high-frequency mark updates**:
   implementing `MzCellMarks` with `markedColumns` and returning only affected
   row keys from `changedRowKeys` relayouts/repaints solely those visible rows
   without rebuilding any widget.
5. **Custom inline editors MUST commit or cancel through table intents**:
   dispatch `MzCommitEditIntent(cell, value, reason, picked: true)` or
   `MzCancelEditIntent(cell)` via `Actions.maybeInvoke(context, ...)`. Never
   mutate app data directly from an editor widget bypassing `MzTableEditing.onEdit`
   (or validation, staging, and row/batch mode break).
6. **Check `draft.holds(cell)` in custom editors when supporting
   `MzRowEditors.all`**: in `MzEditMode.row` with `rowEditors: MzRowEditors.all`,
   non-active editable cells in the same row also mount their editor widgets;
   only the cell where `draft.holds(cell)` is true owns keyboard focus and
   `draft.value`.
7. **Use `MzTableSlots.merge` instead of replacing `MzTableSlots` wholesale**:
   wrapping a table in a raw `MzTableSlots(...)` wipes out Material slots
   installed by `MzMaterialTableTheme` above it. `MzTableSlots.merge` overrides
   only the slots you specify and inherits the rest.
8. **Use `MzSliverTable.planOf(context)` inside `MzTableRow.cells`**: inside
   `groupRowBuilder`, `footerBuilder`, or `buildSpecialRow`, read the table's
   active `MzColumnPlan` with `MzSliverTable.planOf(context)` so your custom row
   tracks live column widths, pinning, order, and horizontal scroll.
9. **Respect `MzCachedParagraph` reference counting (`retain`/`release`/`discard`)**:
   when calling `MzTextCache.maybeOf(context)?.paragraph(...)` in a custom
   painter, call `discard()` immediately if you paint it once and do not store
   it (so capacity-0 caches dispose the `ui.Paragraph` immediately), or pair
   `retain()` with `release()` in `dispose()` if you hold onto it.
10. **Read `MzTableForeground.maybeOf(renderObject)` only during layout or
    paint**: `MzTableForeground.rowY(index, top)` translates row coordinates
    into the `foregroundBuilder` box's local Y coordinate accounting for scroll
    offset, sliver overlap, and `leadingRows` pinning. Never call it from
    `build()` or cache stale Y offsets across scrolls.

## Progressive-Disclosure References

- [`references/custom-painters-and-rows.md`](references/custom-painters-and-rows.md) —
  `MzTableStyle`, `MzTableState`/`MzTableStates`, `MzCellStyle`, `MzRowStyle`,
  `MzRowDecoration`/`MzRowDecorationScope`, `MzCellPainter`, `MzCellPaints`,
  `MzCellMarks`, `MzMergedCells`, `MzCellTooltips`, `MzTableRow.cells`,
  `MzHeaderPartsBuilder`, and `package:mz_table/extension.dart` (`MzTextCache`,
  `MzCachedParagraph`, `MzTableForeground`, `mzTableCursorRowOf`).
- [`references/custom-editors-and-slots.md`](references/custom-editors-and-slots.md) —
  Built-in editors & `MzCellEditorStyle`/`MzCellEditorThemeData`, authoring
  custom `MzCellEditorBuilder`s with `MzEditDraft` and intents,
  `MzDeferredEditor`, all 16 `MzTableSlots`, and
  `MzMaterialTableSlots.decoratedEditors`.

## Minimal Executable Example

A custom `MzCellPainter` (progress bar painted under text), custom
`MzCellEditorBuilder` (stepper committing via `MzCommitEditIntent`),
`MzTableHeader.partsBuilder`, `MzTableSlots.merge` tooltip override, and
`MzTextCache` lifecycle from `package:mz_table/extension.dart`:

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';

class Metric {
  Metric(this.id, this.name, this.score);

  final int id;
  final String name;
  int score;
}

final metrics = [Metric(1, 'Latency', 4), Metric(2, 'Throughput', 5)];

/// Custom cell painter: draws a progress bar behind the cell's text and
/// returns `false` so the table still paints `MzColumn.text` over it.
bool paintScoreBar(Canvas canvas, Rect rect, MzCellPaintDetails details) {
  if (details.column.id != 'score') return false;
  final fraction = (metrics[details.row].score / 5).clamp(0.0, 1.0);
  final bar = Rect.fromLTWH(
    rect.left + 4,
    rect.top + 6,
    (rect.width - 8) * fraction,
    rect.height - 12,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(bar, const Radius.circular(4)),
    Paint()..color = const Color(0x331565C0),
  );
  return false;
}

/// Custom inline cell editor: increments the score and commits via
/// `MzCommitEditIntent`, or cancels via `MzCancelEditIntent`.
class ScoreStepperEditor extends StatelessWidget {
  const ScoreStepperEditor({
    required this.cell,
    required this.draft,
    super.key,
  });

  final MzTableVicinity cell;
  final MzEditDraft draft;

  @override
  Widget build(BuildContext context) {
    final current = draft.value is int ? draft.value! as int : 0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Flexible(
          child: GestureDetector(
            onTap: () => Actions.maybeInvoke(
              context,
              MzCommitEditIntent(
                cell,
                (current % 5) + 1,
                MzCellEditEndReason.enter,
                picked: true,
              ),
            ),
            child: Text('$current / 5', overflow: TextOverflow.ellipsis),
          ),
        ),
        GestureDetector(
          onTap: () => Actions.maybeInvoke(context, MzCancelEditIntent(cell)),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Text('×'),
          ),
        ),
      ],
    );
  }
}

/// Table combining a custom painter, a custom editor, custom header parts,
/// and a custom `MzTableSlots.merge` tooltip bubble.
Widget customMetricsTable({
  required ValueChanged<MzCellEditEvent> onEdit,
  MzTableController? controller,
}) => MzTableSlots.merge(
  tooltipBuilder: (context, message) => DecoratedBox(
    decoration: const BoxDecoration(color: Color(0xFF1E293B)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Text(message, style: const TextStyle(color: Color(0xFFFFFFFF))),
    ),
  ),
  child: MzTable.builder(
    controller: controller,
    rowCount: metrics.length,
    rowKey: (row) => metrics[row].id,
    columns: [
      MzColumn(id: 'name', title: 'Metric', text: (row) => metrics[row].name),
      MzColumn(
        id: 'score',
        title: 'Score',
        numeric: true,
        width: const MzColumnWidth.fixed(120),
        value: (row) => metrics[row].score,
        text: (row) => '${metrics[row].score} / 5',
        editor: (context, cell, draft) =>
            ScoreStepperEditor(cell: cell, draft: draft),
      ),
    ],
    header: MzTableHeader(partsBuilder: (context, parts) => parts.arrange()),
    style: const MzTableStyle(painter: paintScoreBar),
    navigation: const MzTableNavigation.cells(),
    editing: MzTableEditing(onEdit: onEdit),
  ),
);

void main() {
  final widget = customMetricsTable(onEdit: (_) {});
  assert(widget.key == null, 'builds a customized table subtree');

  // Standalone MzTextCache from package:mz_table/extension.dart can be
  // sized, queried, and disposed cleanly.
  final cache = MzTextCache(capacity: 16);
  assert(cache.capacity == 16, 'cache capacity configured');
  cache.dispose();
}
```
