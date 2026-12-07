# Drag-and-Drop Reorder, Section Drag & Tree Drop-Into

`MzSliver` has a built-in, opt-in drag-and-drop reorder engine supporting 1D
lists, 2D grids, reflowing masonry, multi-item drag sets, section drags,
tree drop-into with spring-loaded hover expand, keyboard moves, and screen-reader
actions. **The caller owns data mutation in `onReorder(MzReorderDrop)`.**

## Core Configuration: `MzReorderConfig` & `MzReorderMotion`

### Key `MzReorderConfig` Parameters

| Parameter | Default | Behaviour |
|---|---|---|
| `enabled` | `true` | Toggle reorder on/off live without remounting rows. |
| `onReorder` | `null` | `MzReorderDropCallback` — **asserted non-null whenever `enabled: true`**; called once on a valid drop (not on cancel). Mutate your data here. |
| `onReorderStart` | `null` | `void Function(int sourceIndex)?` — called when drag lifts. |
| `onReorderUpdate` | `null` | `void Function(MzReorderDrop drop)?` — called whenever target/gap changes mid-drag. |
| `onReorderEnd` | `null` | `MzReorderEndCallback` (`MzReorderEnd`: `fromIndex`, `drop`, `dropped`, `cancelled`) — called when a drag commits or cancels (Escape, cancelled pointer, `cancelReorder()`); **not** called if aborted by config/tree changes (reorder disabled, sliver unmounted, or data shrunk past the dragged item) — read `MzSliverState.isDragging` in `build` for live drag state. |
| `canDrag` | `null` | `MzReorderDragPredicate` (`bool Function(int)`) — when `null`, all items & headers are draggable, **except pinned footers** (`kind.isFooter && kind.pinned` are non-draggable by default; provide `canDrag` to override). |
| `canDropTo` | `null` | `MzReorderDropPredicate` (`bool Function(MzReorderDrop)`) — single rule checked for drag, keyboard, and screen-reader targets. When `null`, any drop is allowed except crossing pinned/unpinned boundaries. |
| `canMoveTo` | `null` | `MzReorderMovePredicate` (`bool Function(int from, int to)`) — overrides `canDropTo` for keyboard/screen-reader moves (e.g. moving a tree node past an expanded sibling). |
| `allowDropInto` | `false` | Enables dropping onto the **middle half** of an item in **one-axis lists only** (not 2D grids; sets `drop.isInto == true`, `drop.intoIndex != null`, `drop.edge == MzDropEdge.onto`). |
| `onDropIntoHover` | `null` | `void Function(int index)?` — spring-loaded hover callback fired after hovering over a drop-into target for `motion.dropIntoHoverDuration` (e.g. auto-expand a collapsed folder/sprint). |
| `rangeOf` | `null` | `MzReorderRangeResolver` (`(int, int)? Function(int)`) — constrains an item's drag to `[start, end)` (e.g. keep a row inside its sibling range). |
| `dragSetOf` | `null` | `MzReorderDragSetResolver` (`List<int> Function(int)`) — drags multiple items together (return `MzIndexRange(start, length)` for contiguous ranges with zero allocation). |
| `headerDragMovesSection` | `true` | Dragging any header (both pinned and loose `pinned: false`) moves the entire section together. |
| `longPressEnabled` | `null` | Enables whole-row long-press pickup. `null` follows `defaultTargetPlatform` (enabled on iOS/Android/Fuchsia, disabled on desktop; does not read `ThemeData.platform`) **regardless of whether `MzDragHandle` is used** — pass `longPressEnabled: false` on mobile if using explicit handles without whole-row long press. |
| `proxyDecorator` | `null` | Decorates the lifted `OverlayPortal` proxy (`MzProxyDecorators.elevated`, `.elevatedWith(...)`, `.original`, `.transparent`, or custom `(child, index, animation)`). Built-in decorators use pure `PhysicalModel` / `PhysicalShape` and inherit enclosing `Material` / `Theme` ancestors even when scrolled offscreen. |
| `dragSourceMode` | `MzDragSourceMode.hidden` | What stays in the resting slot: `.hidden` (hides at renderer/semantics level without destroying child `State`), `.ghost` (at `dragSourceOpacity` = `0.4`), or `.original`. |
| `dropIndicator` | `null` | When `null`, defaults to `MzLineDropIndicator` (1D) or `MzHighlightDropIndicator` (grid), both auto-hidden while `motion.displaceDuringDrag == true` (except `MzDropEdge.onto`, which still paints `MzHighlightDropIndicator`). Passing an explicit indicator (`MzLineDropIndicator`, `MzHighlightDropIndicator`, or custom) paints even when `displaceDuringDrag == true` (`MzLineDropIndicator` strokes a border on `MzDropEdge.onto`). |
| `sectionDropIndicator` | `null` | `MzSectionDropIndicatorResolver` (`MzDropIndicator? Function(MzSectionInfo)`) — highlights the destination section (use `MzSectionDropIndicator(area: MzSectionDropArea.section` or `.decoration)`). |
| `dragBoundaryProvider` | `null` | `DragBoundaryDelegate<Rect>? Function(BuildContext)?` — constrains proxy movement inside a custom boundary. |
| `semanticAnnouncementBuilder` | `null` | `MzReorderSemanticAnnouncer` (`MzReorderSemanticEvent`: `pickup`, `move`, `drop`, `cancel`); `MzReorderConfig.englishAnnouncements` is a built-in English announcer. |
| `semanticActionsOnChild` | `false` | When `true`, exposes reorder actions via `MzReorderSemanticActions.maybeOf(context)` so your row widget can attach them to a specific child `Semantics` node. |
| `motion` | `const MzReorderMotion()` | Animation & auto-scroll tuning. |

### `MzReorderMotion` Defaults

- `displaceDuringDrag`: `true` (set `false` for static-slot line indicator drags)
- `pickupAnimationDuration`: `250 ms`
- `displaceAnimationDuration`: `200 ms`
- `dropIntoHoverDuration`: `500 ms` (dwell time before `onDropIntoHover` fires)
- `autoScrollerVelocityScalar`: `50` (must be finite and positive)

Both `MzReorderConfig` and `MzReorderMotion` support `copyWith(...)`.

## Understanding `MzReorderDrop`

| Field | Meaning |
|---|---|
| `fromIndex` | Index of the dragged item (in pre-drop structural indices, counting headers & footers). |
| `indices` | All dragged indices (single `[fromIndex]`, multi-select list, or `MzIndexRange` for section drags). `count == indices.length`. |
| `insertIndex` | Pre-removal insertion gap (`0..itemCount`). **Note**: adjust if removing `fromIndex < insertIndex`. |
| `toIndex` | Post-removal destination index for the dragged item. |
| `edge` | `MzDropEdge.before`, `MzDropEdge.after`, or `MzDropEdge.onto`. |
| `isInto` / `intoIndex` | `true` and target item index when dropping **into** a row (`allowDropInto: true`). |
| `beforeIndex` / `afterIndex` | Structural indices immediately before/after the drop gap (if any). |
| `sectionIndex` | Header index of the destination section (if any). |
| `isNoOp` | `true` when the drop leaves item order unchanged. |

### Mutating Your List Safely in `onReorder`

Always use `drop.toIndex` (post-removal destination), not `drop.insertIndex`,
to avoid off-by-one bugs:

```dart
import 'package:mz_slivers/mz_slivers.dart';

void applyReorder<T>(List<T> items, MzReorderDrop drop) {
  if (drop.isNoOp) return;
  if (drop.count == 1) {
    // Single item: remove at fromIndex, insert at post-removal toIndex.
    items.insert(drop.toIndex, items.removeAt(drop.fromIndex));
    return;
  }
  // Multi-item or whole-section drag (drop.indices is always ascending):
  final moved = [for (final i in drop.indices) items[i]];
  for (final i in drop.indices.reversed) {
    items.removeAt(i);
  }
  items.insertAll(drop.toIndex, moved);
}
```

## Drag Handles & Live Overlay Context (`MzReorderableItemInfo`)

- **`MzDragHandle(child:, cursor:, enabled:, supportedDevices:)`**: immediate
  drag handle; automatically ignores non-draggable items (`canDrag == false` or
  pinned footers) so it never steals scroll gestures. When `cursor` is omitted,
  shows `SystemMouseCursors.grab` only on draggable items, switches to
  `SystemMouseCursors.grabbing` while actively dragging (including inside the
  overlay proxy), and leaves the default cursor on non-draggable items.
- **`MzDragHandle.longPress(child:, cursor:, enabled:, supportedDevices:)`**:
  delayed long-press handle (forwards `supportedDevices` cleanly for touch/mouse).
- **`MzOverlayDragHandle(child:, handle:, start:, cursor:, enabled:)`**:
  positions a floating drag handle overlaid on `child` (offset by `start`).
- **`MzReorderableItemInfo.of(context)` / `.maybeOf(context)`**: returns
  `MzReorderableItemInfo(index:, kind:)` inside any item of a reorderable
  `MzSliver` **and inside the lifted overlay proxy**, updating live if the list
  mutates mid-drag!
- **Re-entrancy safety**: calling `MzSliver.of(context).cancelReorder()`,
  mutating the list, or unmounting the sliver inside `onReorderStart`,
  `onReorderUpdate`, `onReorder`, `onReorderEnd`, or `onDropIntoHover` is fully
  guarded and leaks zero gesture recognizers or layers.

## Complete Reorderable Tree Recipe (Drop-Into + Spring-Loaded Hover Expand)

```dart
import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart';

typedef TreeRow = ({String id, int depth, String title, bool isFolder});

Widget buildReorderableTree({
  required List<TreeRow> rows,
  required Object dataVersion,
  required bool Function(int from, int into) isDescendant,
  required void Function(int folderIndex) expandFolder,
  required void Function(MzReorderDrop drop) applyDrop,
}) => CustomScrollView(
  slivers: [
    MzSliver.builder(
      itemCount: rows.length,
      itemExtent: 48,
      dataVersion: dataVersion,
      findChildIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        final i = rows.indexWhere((r) => r.id == key.value);
        return i < 0 ? null : i;
      },
      reorder: MzReorderConfig(
        allowDropInto: true,
        onDropIntoHover: (index) {
          if (rows[index].isFolder) expandFolder(index);
        },
        canDropTo: (drop) {
          if (drop.isInto) {
            final into = drop.intoIndex!;
            return rows[into].isFolder && !isDescendant(drop.fromIndex, into);
          }
          return true;
        },
        onReorder: applyDrop,
        proxyDecorator: MzProxyDecorators.elevatedWith(
          elevation: 8,
          borderRadius: BorderRadius.circular(10),
        ),
        dropIndicator: const MzLineDropIndicator(
          color: Color(0xFF1565C0),
          thickness: 2,
        ),
        sectionDropIndicator: (MzSectionInfo _) => const MzSectionDropIndicator(
          area: MzSectionDropArea.decoration,
          radius: 10,
        ),
        motion: const MzReorderMotion(
          displaceDuringDrag: true,
          dropIntoHoverDuration: Duration(milliseconds: 450),
        ),
        semanticAnnouncementBuilder: MzReorderConfig.englishAnnouncements,
      ),
      itemBuilder: (context, index) {
        final row = rows[index];
        final info = MzReorderableItemInfo.maybeOf(context);
        return Padding(
          key: ValueKey<String>(row.id),
          padding: EdgeInsetsDirectional.only(start: row.depth * 20.0 + 12),
          child: Row(
            children: [
              const MzDragHandle(child: Icon(Icons.drag_indicator, size: 18)),
              const SizedBox(width: 8),
              Expanded(child: Text(row.title)),
              if (info != null) Text('#${info.index}'),
            ],
          ),
        );
      },
    ),
  ],
);
```

## Programmatic Moves

Use `MzSliverState` (via `GlobalKey<MzSliverState>` or `MzSliver.of(context)`):

- `state.moveItem(from, to)` — validates against `canDrag` / `canMoveTo` / `canDropTo` / `rangeOf` and emits `onReorder`.
- `state.moveSection(header, to)` — moves a whole section cleanly.
- `state.cancelReorder()` — aborts any active drag immediately.
- `state.startDragRequest(index:, event:, recognizer:)` — integrates custom pointer recognizers.
