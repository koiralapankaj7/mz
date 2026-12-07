# Layouts, Delegates & State

## Choosing a Constructor

- **`MzSliver.builder(...)`**: convenience constructor for indexed data (creates
  an `MzSliverChildBuilderDelegate` internally). Supports `itemCount`,
  `itemBuilder`, `itemKindBuilder`, `itemExtent`, `itemExtentBuilder`,
  `itemSectionBuilder`, `itemSectionEndBuilder`, `findChildIndexCallback`,
  `revisionBuilder`, and `dataVersion`.
- **`MzSliver(delegate: ...)`**: accepts any `MzSliverChildDelegate`:
  - `MzSliverChildBuilderDelegate` — reusable indexed builder delegate (same
    parameters as `MzSliver.builder`, including `revisionBuilder` to skip
    rebuilding unchanged mounted rows across delegate updates).
  - `MzSliverChildListDelegate(children)` — static widget list (supports
    `MzSliverGroup`, `MzSliverHeader`, `MzSliverFooter`).
  - Custom subclass of `MzSliverChildDelegate` — override `childCount`,
    `build`, `kindOf`, `extentOf`, `itemExtent`, `uniformItems`,
    `tellsSections`, `sectionOf`, `sectionEndOf`, `findChildIndexCallback`,
    `findIndexByKey`, `revisionOf`, `dataVersion`, `structureChanged`.
- **`MzSliver.list(children: [...])`**: shorthand for `MzSliver(delegate:
  MzSliverChildListDelegate(children))`.

### `MzSliver` Wrapper & Lifecycle Options (shared across all 3 constructors)

| Parameter | Default | Purpose |
|---|---|---|
| `layout` | `const MzListLayout()` | Layout strategy (`MzListLayout`, `MzGridLayout`, `MzMasonryLayout`, or custom `MzSliverLayout`). Swapping never rebuilds items. |
| `addRepaintBoundaries` | `true` | Gives each item its own repaint boundary (merged with semantic index into one render object). |
| `addAutomaticKeepAlives` | `true` | Wraps each item in `AutomaticKeepAlive`. Set `false` for pure display lists to save one `StatefulElement` per row. |
| `addSemanticIndexes` | `true` | Sets semantic index per row (controlled by `semanticIndexOffset` = `0` and optional `semanticIndexCallback`). |
| `addTickerModes` | `false` | Per-item `TickerMode` (automatically enabled when `pacing` or `itemReuse` is set). |
| `focus` | `const MzSliverFocus()` | Pin-aware keyboard traversal & arrow keys. |
| `pinning` | `const MzSliverPinning()` | Leading release mode (`MzPinRelease.atEnd` / `.slide`) and `clipRows`. |
| `scrollAnchoring` | `false` | Keeps first visible non-pinned item anchored across insertions/removals above viewport. |
| `layoutTransition` | `null` | `AnimationStyle(duration:, curve:)` for animated FLIP layout swaps. |
| `sectionDecoration` | `null` | Painted section card/background (`MzSectionDecoration`). |
| `sectionSpacing` | `null` | Extra main-axis space around sections (`MzSectionSpacing`). |
| `skeleton` | `null` | Painted skeleton bars for unbuilt paced items (`MzSliverSkeleton`). |
| `reorder` | `null` | Opt-in drag-and-drop (`MzReorderConfig`). |
| `pacing` | `null` | Opt-in progressive frame-budgeted mounting (`MzMountPacing`). |
| `itemReuse` | `null` | Opt-in element reuse pool (`MzSliverItemReuse`). |
| `extentEasing` | `null` | Opt-in smooth scrollbar extent corrections (`MzExtentEasing`). |

## Built-In Layouts

### 1. `MzListLayout`

```dart
import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart';

Widget buildDividedList(List<String> items) => CustomScrollView(
  slivers: [
    MzSliver.builder(
      itemCount: items.length,
      itemExtent: 52,
      layout: const MzListLayout(
        spacing: 4,
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        divider: MzSliverDivider(
          color: Color(0x1F000000),
          thickness: 1,
          indent: 16,
          endIndent: 16,
        ),
        estimatedItemExtent: 52,
        estimatedHeaderExtent: 40,
      ),
      itemBuilder: (context, index) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(items[index]),
      ),
    ),
  ],
);
```

- **Extent precedence**: `MzListLayout.itemExtent` (plain items only) →
  delegate `itemExtentBuilder` (all item kinds: items, headers, and footers) or
  delegate `itemExtent` / `MzSliver.builder(itemExtent:)` (**plain items only**;
  headers and footers measure dynamically unless you use `itemExtentBuilder`;
  passing both `itemExtent` and `itemExtentBuilder` asserts) → measured extent →
  `estimatedItemExtent` / `estimatedHeaderExtent`.
- **`MzSliverDivider`**: painted by the sliver in one pass **only between
  consecutive plain items** (skips **all** headers and footers — both pinned and
  loose — as well as `sectionSpacing` gaps, honors `padding` LTR/RTL, and clips
  inside rounded `sectionDecoration` cards). Supports `copyWith` and
  `MzSliverDivider.lerp`.

### 2. `MzGridLayout`

Use `MzGridLayout.count(...)`, `MzGridLayout.extent(...)`, or
`MzGridLayout(gridDelegate: anySliverGridDelegate)`:

```dart
import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart';

Widget buildGrid(List<({int id, String label})> tiles) => CustomScrollView(
  slivers: [
    MzSliver.builder(
      itemCount: tiles.length,
      findChildIndexCallback: (key) {
        if (key is! ValueKey<int>) return null;
        final idx = tiles.indexWhere((t) => t.id == key.value);
        return idx < 0 ? null : idx;
      },
      layout: MzGridLayout.extent(
        maxCrossAxisExtent: 220,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.2,
        padding: const EdgeInsets.all(16),
      ),
      itemBuilder: (context, index) => Card(
        key: ValueKey<int>(tiles[index].id),
        child: Center(child: Text(tiles[index].label)),
      ),
    ),
  ],
);
```

- Headers and footers (`MzSliverItemKind.header` / `.footer`) automatically span
  the full cross axis and close the preceding grid run cleanly.
- Pass `mainAxisExtent:` to fix row height independently of `childAspectRatio`.

### 3. `MzMasonryLayout`

Variable-height columns driven by `MzMasonryGridDelegate`
(`MzMasonryGridDelegateWithFixedCrossAxisCount`,
`MzMasonryGridDelegateWithMaxCrossAxisExtent`, or shorthand `.count` / `.extent`):

```dart
import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart';

Widget buildMasonry(List<({int id, double height, String title})> cards) =>
    CustomScrollView(
      slivers: [
        MzSliver.builder(
          itemCount: cards.length,
          itemExtentBuilder: (i) => cards[i].height,
          layout: MzMasonryLayout.count(
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            estimatedItemExtent: 120,
            padding: const EdgeInsets.all(12),
          ),
          itemBuilder: (context, index) => SizedBox(
            key: ValueKey<int>(cards[index].id),
            height: cards[index].height,
            child: Card(child: Center(child: Text(cards[index].title))),
          ),
        ),
      ],
    );
```

- Each item is placed in the shortest column; section headers/footers and
  `sectionSpacing` synchronize all columns and span full cross-axis width.
- Supports dynamic measurement when `itemExtentBuilder` returns `null`, with
  deferred placement for large lists.

### 4. Revision Caching with `MzSliverChildBuilderDelegate`

When data updates frequently but most visible rows did not change:

```dart
import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart';

Widget buildRevisionedList(
  List<({int id, int rev, String text})> rows,
  Object version,
) => CustomScrollView(
  slivers: [
    MzSliver(
      delegate: MzSliverChildBuilderDelegate(
        childCount: rows.length,
        dataVersion: version,
        itemExtent: 48,
        revisionBuilder: (index) => rows[index].rev,
        findChildIndexCallback: (key) {
          if (key is! ValueKey<int>) return null;
          final i = rows.indexWhere((r) => r.id == key.value);
          return i < 0 ? null : i;
        },
        builder: (context, index) {
          final row = rows[index];
          return ListTile(
            key: ValueKey<int>(row.id),
            title: Text(row.text),
          );
        },
      ),
    ),
  ],
);
```

## Accessing `MzSliverState` & Navigation

Reach `MzSliverState` via `GlobalKey<MzSliverState>` (from outside) or
`MzSliver.of(context)` / `MzSliver.maybeOf(context)` (from inside an item,
including inside a lifted drag overlay proxy). Use `MzSliver.indexOf(context)`
to read the item's live index from inside any item subtree.

| Member on `MzSliverState` | Behaviour |
|---|---|
| `revealIndex(index, {duration, curve, alignment})` | Scrolls any item (mounted or unmounted) into view between active pin chains. Completes when landed. |
| `ensureVisible(context, {duration, curve, alignment})` | Pin-aware reveal for a mounted descendant `BuildContext`. |
| `visibleRange({whole: false, underPinned: false})` | Returns `({int first, int last})?` for currently visible items (`null` if empty or off-screen). |
| `moveItem(from, to)` / `moveSection(header, to)` | Programmatic reorder obeying `MzReorderConfig` rules. |
| `cancelReorder()` / `startDragRequest(...)` | Cancels an active drag or starts a custom drag request. |
| `isDragging`, `sourceIndex`, `dragIndices`, `insertIndex`, `currentTarget`, `currentDrop`, `sourceItemSize`, `proxyOrigin`, `scrollDirection`, `reverse`, `reorderConfig` | Live read-only state of the sliver and active reorder session. |

## Custom Layouts (`MzSliverLayout`)

For the complete custom-layout guide (invariants, RTL/axis/padding resolution,
pinning, `applyExtentChanges`, `layoutReorderPreview`, custom `paint`, and
direct `MzItemLayoutSink` unit tests), use the dedicated companion skill
**`mz-sliver-custom-layouts`**.

Quick summary of the extension points when built-in list/grid/masonry layouts
are not enough:

- Override `computeLayout({constraints, textDirection, itemCount, items, sink})`
  returning total main-axis extent. Call `sink.ensureSized(itemCount)` and write
  `sink.naturalOffsets`, `sink.extents`, `sink.crossOffsets`, `sink.crossExtents`,
  and `sink.totalExtent`.
- Read item roles, extents, and section spacing from `MzItemExtentSource`:
  `items.kindOf(i)`, `items.extentOf(i)`, `items.spaceBefore(i)`.
- Override `shouldRelayout`, `shouldRepaint`, and optionally
  `applyExtentChanges`, `layoutReorderPreview`, and `paint(MzSliverPaintContext)`
  (`context.canvas`, `context.paintedItems`, `context.pinsAt(i)`,
  `context.paintedEndOf(i)`, `context.fillSpan(...)`).
- Capability flags on `MzSliverLayout`: `itemsHaveRigidMainExtent`,
  `itemsHaveUniformCrossAxis`, `offsetsMonotonic`, `previewsReorder`,
  `reflowsOnReorder`, `supportsTwoAxisReorder`.
