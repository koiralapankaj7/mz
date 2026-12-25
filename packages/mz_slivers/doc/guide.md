# MzSliver guide

`MzSliver` is one custom sliver that lays out lists, grids and masonry
grids with nested pinned headers and footers, virtualizes every item and
supports opt-in drag reorder. It drops into any `CustomScrollView` next to
other slivers. This guide covers the API in depth; the package
[README](../README.md) is the short overview.

## Pay when used

| Feature | Cost when unused |
| --- | --- |
| Pinned headers / footers | Every pin code path is gated off when no header / footer exists |
| Reorder | Zero: `reorder: null` mounts no drag wrappers |
| Dividers, section backgrounds | Zero; when on, painted by the sliver, no widget per row |
| Scroll anchoring | Zero; when on, one record + one lookup per data change |
| Masonry | List and grid keep the direct binary search; only masonry uses running bounds |
| Chunked / timed mounting | Zero; when on, placeholders and paced mounts |

## Quickstart

```dart
import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart';

CustomScrollView(
  slivers: [
    MzSliver.builder(
      itemCount: orders.length,
      itemExtent: 48,
      itemBuilder: (context, i) =>
          OrderRow(key: ValueKey(orders[i].id), order: orders[i]),
    ),
  ],
);
```

## Rows

`MzSliver` takes its rows the way Flutter's lists do:

- `MzSliver.builder(itemCount:, itemBuilder:, ...)`, like
  `ListView.builder`, for big or computed lists;
- `MzSliver.list(children:)`, like `ListView(children:)`, for a short
  list of widgets, where `MzSliverGroup(header:, children:, footer:)`,
  `MzSliverHeader` and `MzSliverFooter` make groups;
- `MzSliver(delegate:)` with any `MzSliverChildDelegate`
  (`MzSliverChildBuilderDelegate`, `MzSliverChildListDelegate`, or a
  subclass of your own), like `SliverList(delegate:)`.

| Builder parameter | Meaning |
| --- | --- |
| `itemCount`, `itemBuilder` (required) | The rows; only mounted rows are built |
| `itemKindBuilder` | The row's `MzSliverItemKind` (default `item`) |
| `itemExtent` / `itemExtentBuilder` | Declared main-axis extent; `null` measures the row |
| `findChildIndexCallback` | Where a row's key went after the data changed (as in `SliverChildBuilderDelegate`); asked once per row measured so far, so answer from a map |
| `revisionBuilder` | Token compared on rebuild: a mounted row whose revision is unchanged keeps its widget (no rebuild) |
| `dataVersion` | An equal non-null version means "same structure": rebuilds skip indexing. None (null) reads every new delegate again |

**Identity.** A row's identity is the key of the widget its builder returns,
else its index, as in Flutter. After a data change the list finds a mounted
row again through `findChildIndexCallback`, else at its index. A row
the callback answers null for stays at its
index while the widget built there has its key, as in Flutter's lists;
another key there means the row left. A moved row keeps its
element, its state and its measured height, on screen or not: on a new
`dataVersion` the callback is asked once for each measured row, so it has to
answer from a map. Without keys or a callback, measured heights stay by
index. A new width drops the heights of the rows that are not mounted, as
their content may wrap anew. With a reuse pool, a row's key is also its content's identity, as
`Widget.canUpdate` reads it: a pooled row given another key mounts its
content anew under the kept wrappers; content without a key updates in
place.

**Kinds and levels.** `MzSliverItemKind` says what a row is: `item`,
`itemAt(level)`, `header(level:, pinned:)` or `footer(level:, pinned:)`.
Groups come from order and levels, like headings in a document: a header
at level L opens a group, a row belongs to the nearest open header below its
level, and a later header at L or lower closes it. A footer closes the open
group at its level (with none open, it is a top-level footer and pins for
the whole list). `item` joins the nearest open group; `itemAt(0)` is a
top-level row. With `closes:`, a header or footer closes the open groups from
that level on and still stacks by its own.

Any new delegate rebuilds the mounted rows (unless `revisionBuilder` says
they are unchanged). Without a `dataVersion` a new delegate is read again
as well, as a `SliverList` lays out again for a new delegate: correct by
default. Keep the same delegate, or an equal non-null `dataVersion`, when
only the layout changes, so a parent rebuild reads only the rows on screen.

### Large lists: keep the structure's version

Rows without kinds and with one extent (or none) cost O(1) to index. Else the
list reads every row's kind and declared extent once per new `dataVersion`, so
that each offset is the exact sum of the extents before it, and none as it
scrolls or rebuilds with the same version:

```dart
MzSliverChildBuilderDelegate(
  childCount: rows.length,
  builder: buildRow,
  itemKindBuilder: (i) => rows[i].isHeader
      ? MzSliverItemKind.header(level: rows[i].depth)
      : MzSliverItemKind.itemAt(rows[i].depth),
  itemExtentBuilder: (i) => rows[i].extent,
  dataVersion: rows.layoutVersion,
)
```

Keep both builders to a lookup: they run once per row, about 25 ms for a
million rows in release Chrome on a laptop. Without a `dataVersion` every rebuild
of the parent is new data, and reads them all again.

A source that knows its sections hands them over as runs instead, so new data
costs its sections and not its rows:

```dart
// Made with the data and kept with it: another object is a new structure.
final runs = MzSliverItemRuns.build((add) {
  for (final section in sections) {
    add(1, kind: const MzSliverItemKind.header(level: 0), extent: 40);
    add(section.rows.length, extent: 56);
  }
});

MzSliverChildBuilderDelegate(
  childCount: runs.itemCount,
  builder: buildRow,
  itemRuns: runs,
  // Rows that measure although they declare an extent (an open detail area).
  measuredItems: openRows,
)
```

`measuredItems` is no part of the structure: opening one row reads no other, in
runs and with an `itemExtentBuilder` alike.

### Scroll anchoring

`MzSliver(scrollAnchoring: true)` keeps the first visible non-pinned item
still when items are inserted or removed above it (live feeds, history
loading above, collapsing a section above the viewport). If the anchor itself
is removed, the next surviving item takes its place. Anchoring is skipped at
the list start so new items there stay visible.

## Sections and pinning

A header pins to the leading edge while its section scrolls; footers pin to
the trailing edge. Nest sections by giving headers deeper levels, at any
depth. The chain of active headers stacks at the top.
Pinned rows always leave some of the viewport for the others, if only a pixel:
a header or footer that would take the last of it, on a short viewport or at a
large text scale, scrolls with its rows, and so do the deeper ones. Headers
come before footers, and outer ones before inner ones.
`pinning: MzSliverPinning(release: MzPinRelease.slide)` makes the chain slide
into the next sliver (the default, `MzPinRelease.atEnd`, holds it until the
list's content has scrolled out).
By default (`MzSliverPinning(clipRows: true)`), scrolling items clip cleanly at
the inner edges of held pinned headers and footers — so scrolled items never
bleed behind transparent, rounded, or margined pinned headers, and nested
receding headers clip cleanly under outer pinned headers. Pass
`MzSliverPinning(clipRows: false)` when using translucent or frosted-glass
pinned headers/footers that should reveal scrolling items behind them.

A **group header that should scroll away** is
`MzSliverItemKind.header(level:, pinned: false)` (`MzSliverHeader(pinned:
false)`): it scrolls with its rows but still opens a group for decorations,
spacing and section drags. A footer with `pinned: false` likewise scrolls but
still closes its group (`MzSectionSpacing.beforeFooter`,
`MzSectionDecoration.includeFooter`).

`sectionDecoration: MzSectionDecoration(...)` paints one `Decoration`
behind every section, from its header to its last item, and
`sectionDecoration: MzSectionDecoration.builder((section) => ...)` one
per section from `MzSectionInfo` (`headerIndex`, `depth`, `itemCount`,
`isInnermost`; null leaves a section bare), as `WidgetStateProperty.all` and
`.resolveWith`; nested sections paint over their parents. A plain fill is `MzSectionDecoration(decoration: BoxDecoration(color:
...))`; any `Decoration` works: rounded corners, borders, gradients, shadows
or images. `sectionSpacing` takes the same two forms
(`MzSectionSpacing(...)`, `MzSectionSpacing.builder(...)`) for the gaps
around sections: each section is resolved once, as its start is read, and
a new builder on a rebuild is asked for the sections on screen only. `margin` insets the decorated area from the section's extent
(negative values reach into the spacing), `includeHeader` /
`includeFooter` choose whether the header and the section's own footer are
covered, `followsPin: true` keeps the card's leading/trailing edges and
rounded corners pinned around scrolling rows, `borderOnTop` (default `true`)
paints `BoxDecoration.border` over rows, and `clipBehavior` defaults to
auto `Clip.antiAlias` for rounded decorations. It paints under every row, with one
cached `BoxPainter` per section and no widgets, so it costs the same in
lists, grids and masonry, in either axis and direction, and while dragging.
Rows keep their layout: pad row content to keep it off the decoration's
edges. Return equal decorations across calls (const or cached) so painters
are reused.

```dart
MzSliver(
  delegate: delegate,
  sectionDecoration: MzSectionDecoration.builder(
    (section) => const MzSectionDecoration(
      decoration: BoxDecoration(
        color: Color(0x14000000),
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
      margin: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
  ),
)
```

## Layouts

| Layout | Use for |
| --- | --- |
| `MzListLayout(spacing:, padding:, divider:, itemExtent:, estimatedItemExtent:, estimatedHeaderExtent:)` | Rows. `itemExtent` forces the rows that do not pin to one extent in this layout, over the delegate's; `divider` paints a line between consecutive items (not next to headers); the estimates are the extents assumed for rows and headers that measure, before they do |
| `MzGridLayout(gridDelegate:)`, `MzGridLayout.count(crossAxisCount:)`, `MzGridLayout.extent(maxCrossAxisExtent:)` | Any `SliverGridDelegate` (`.count` and `.extent` build Flutter's two, like `GridView.count` / `GridView.extent`); sections restart the grid |
| `MzMasonryLayout(gridDelegate:, mainAxisSpacing:, crossAxisSpacing:, estimatedItemExtent:)` | Staggered grids: measured items go into the shortest column; headers span the row. `gridDelegate` gives the columns: `MzMasonryGridDelegateWithFixedCrossAxisCount(crossAxisCount:)` or `MzMasonryGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent:)`, like Flutter's grid delegates; `MzMasonryLayout.count(crossAxisCount:)` and `.extent(maxCrossAxisExtent:)` build them for you |
| Custom `MzSliverLayout` | See [custom_layout.md](custom_layout.md) |

Extents are declared in the delegate, and every mode is open to items
and headers alike, in every layout. A list layout's `itemExtent` overrides
them in that layout only (the same delegate measures in a masonry, and a
swap reuses its index); `MzSliverLayout.itemExtent` states the precedence:

| Mode | How |
| --- | --- |
| One fixed extent | `itemExtent:` (plain items; headers measure) |
| Per item | `itemExtentBuilder:` (headers too) |
| Measured, with the app's estimate | no extent; the layout's `estimatedItemExtent:` and `estimatedHeaderExtent:` (every header, pinned or not) |
| Mixed | an `itemExtentBuilder` that answers null for the rows that measure |
| Forced by one layout | `MzListLayout(itemExtent:)` |

A grid's cells take its grid delegate's extent; its headers take the modes
above.

Swapping layouts (list ↔ grid, column count) re-runs layout only; mounted
children are not rebuilt.

`layoutTransition: AnimationStyle(duration: Duration(milliseconds: 300))`
(curve `Curves.easeInOut` unless the style gives one) animates the change: each visible item slides from
where it was painted to its new place, laid out once at its final size, so
animation frames only repaint (heavy rows animate for free; measured
unchanged frame cost). Items change size at once, items that were off screen
appear in place and pinned items stay put. The feature is self-contained in
`lib/src/render/layout_transition.dart`; its hooks are marked `layout transition`.

## Heavy rows

By default, every item mounts in the frame it enters the cache area, as in
`SliverList`; after a layout swap, off-screen rows relayout a few per frame.
`pacing: MzMountPacing(...)` spreads mounting over frames. With it,
cache-area items with a fixed extent (declared in the delegate, a list layout's, or a grid's)
mount while the frame's measured mount time stays within 3 ms and finish
over the next frames; one that scrolls into view first mounts at once.
None of this is visible. What remains is the cost of visible rows
themselves: when many heavy rows appear at once (expanding a section, a
layout swap), use the options below, all fields of `MzMountPacing`, given
as `MzSliver(pacing: MzMountPacing(...))`.

- `progressiveMounting: true` paces visible rows too: each frame mounts new
  rows within 1 ms of measured mount time (`mountTimeBudget` overrides it),
  visible first and at least one; the rest show the pacing's
  `placeholderBuilder` (or
  nothing) and fill in over the next frames. The list's first frame,
  programmatic jumps (`jumpTo`, `revealIndex`), headers and footers held
  at an edge and measured rows always mount at once; a header or footer
  with a declared extent that scrolls like an item is paced with the rows. Rich rows (three text fields): expansion p95
  39 → 9 ms, whole run p95 32 → 7 ms; a screenful of new heavy rows fills in
  over roughly 15 frames. Give it a placeholder with the row's footprint.
  The example's Features → Heavy rows tab compares both modes.
- `mountTimeBudget: Duration(milliseconds: 1)` with `chunkedMountBudget: n`
  times real mounts and admits new rows per frame while the running average
  fits; the rest show the `placeholderBuilder` and promote over the next frames,
  visible items first. Pinned items never defer. Use it for rows with text
  fields, charts or many controls. Taps on a placeholder do nothing, so match
  its footprint and colours.
- `mountBudgetIncludesLayout: true` times each new row's first layout as
  well as its mount, and paces on both. Use it when rows are cheap to build
  but costly to lay out (painted or shaped text, many `Text` widgets): timed
  on mount alone, many such rows fit in a frame's budget and the frames
  after a jump run long. In `cv_bench`'s grid, the frames after a far jump
  went from p50 12 ms to 5 ms.
- mz_table's `MzDeferredEditor` shows a display until the cell is focused
  or tapped, then mounts the editor; only the active cell pays for a
  `TextField`.
- `addAutomaticKeepAlives: false` for read-only rows saves an element per
  row.

### Scrollbar drags and flings

When the user scrolls more than a viewport in one frame (dragging the
scrollbar thumb, a fast fling), every frame would replace the whole window.
With `pacing`, the list then builds only the visible items, as
placeholders (`MzMountPacing.placeholderBuilder`, or blank), skips the cache area,
and parks the rows it drops, releasing a few per frame. Once scrolling settles it promotes the
placeholders visible-first, `mountTimeBudget` (3 ms when unset) of measured
mounting (and first layout with `mountBudgetIncludesLayout`) per frame, then
fills the cache area. Placeholders are not promoted in a frame the drag has
already moved past them. Programmatic jumps
(`jumpTo`, `revealIndex`) are not scrolling and build real rows at once.
Any `MzMountPacing`, even `const MzMountPacing()`, turns this on; without
one, every frame of the drag mounts the rows it shows.

Without a `placeholderBuilder` those frames are blank. Set
`skeleton: MzSliverSkeleton(color: ...)` to have the sliver paint bars in
the unbuilt visible rows instead: no widgets, only a few rounded
rectangles per row from the item extents, so it costs about what blank
does (about 0.1 ms per frame more in a 100k-row profile web build, against
about 0.4 ms for a placeholder widget). A `placeholderBuilder` takes over
when present.

## Navigation and focus

- `MzSliverState.revealIndex(index, alignment:)` scrolls any item
  (mounted or not) between the pin chains. `alignment` null scrolls the
  least distance; `0` puts it below the headers, `0.5` centers it. The
  list's state is its public face, as `SliverReorderableListState` is:
  reach it with `MzSliver.of(context)` from a context inside the list, or
  with a `GlobalKey<MzSliverState>` from above it:

  ```dart
  final list = GlobalKey<MzSliverState>();
  // MzSliver(key: list, delegate: delegate), then:
  await list.currentState!.revealIndex(120, alignment: 0);
  ```

  The future completes when the item has landed (after the animation and
  the corrections that place items measured on the way), or at once when
  the index is not an item of the data the list last laid out.
- `MzSliverState.revealPage(index, forward:)` scrolls one page on from an
  item or one page back, as Page Down and Page Up do,
  and gives the items that show there, for the focus to go on to. Pages
  follow one another without a gap, whatever the extents of the items.
- `MzSliver.of(context).ensureVisible(context)` reveals the item
  containing a mounted widget.
- `MzSliver.of(context).visibleRange()` gives the first and last item shown
  between the pinned items; `MzSliver.indexOf(context)` the item a
  widget is in.
- Tab traversal, caret reveal and click-to-focus are pin-aware: a focused
  row is never hidden behind pinned headers. `focus: MzSliverFocus(arrowKeyTraversal: true)`
  maps arrow keys to directional focus (web maps them to scrolling otherwise).
- With `addAutomaticKeepAlives` (default), a row whose text field holds
  focus stays alive when scrolled out of the cache area. Rows that pacing
  parks release focus.

## Reorder

```dart
MzSliver(
  delegate: delegate,
  reorder: MzReorderConfig(
    onReorder: (drop) => setState(() => move(drop.fromIndex, drop.toIndex)),
    canDrag: (index) => delegate.kindOf(index).isItem,
    // Rows land next to rows: the list has no kind rule of its own.
    canDropTo: (drop) => [drop.beforeIndex, drop.afterIndex]
        .any((i) => i != null && delegate.kindOf(i).isItem),
  ),
);
```

- A move reports its events with `SliverReorderableList`'s names:
  `onReorderStart(index)`, `onReorderUpdate(drop)` as a drag's target
  changes, `onReorderEnd(index)` as it ends, then `onReorder(drop)` with
  the committed `MzReorderDrop`. A cancelled move (or one that drops where
  it started) ends without `onReorder`. Every
  move is one drop: of one row, of a `dragSetOf` set or of a section. The
  list moves nothing and decides nothing about kinds: give your rules in
  `canDrag(index)` (may it lift) and `canDropTo(drop)` (may it land
  there: between rows or into one, in a section; a drag, a key and a
  screen reader ask the same), `canMoveTo(from, to)` when the keyboard
  and screen-reader moves follow a rule of their own (a tree moving a
  row past an expanded sibling), and `rangeOf`. By default a drag lands anywhere
  except across pinned and unpinned rows, and a header only at a section
  boundary.
- Indices are structural (they count headers and footers); translate them to
  your source indices. `drop.toIndex` is the post-removal index (Flutter's
  `ReorderableListView.onReorder` counts it before the removal).
- Use `MzDragHandle` / `MzDragHandle.longPress` inside rows (shows a `grab`
  cursor only on draggable rows and `grabbing` while dragging); long-press
  anywhere follows the platform by default.
- Grids reorder in two dimensions: cells shift into their neighbours' cells.
  Masonry reflows: while a tile hovers, every following tile animates to the
  column and position it would take with the tile dropped there, and the
  drop lands where the preview showed.
- **Sections:** dragging a header moves its whole section (header, rows,
  nested sections, footer). While dragged, the header behaves like a
  dragged row (neighbours slide aside one row at a time, its rows stay
  put) and the gap opens only at section boundaries. `onReorder` gets the
  section's items in `drop.indices`: remove `drop.count` items at
  `drop.indices.first`, insert them at `drop.toIndex`. Screen-reader
  actions on headers move sections too.
  `headerDragMovesSection: false` moves the header alone.
- **Trees:** `allowDropInto: true` lets one-axis lists drop a row
  *into* another (`drop.intoIndex`) (reparent, move into a folder or group).
  Hovering the middle half of an accepting row highlights it
  (`MzDropEdge.onto`); the edges still reorder between rows. Pass
  `onDropIntoHover(index)` to spring-load collapsed folders after
  `MzReorderMotion.dropIntoHoverDuration` (500 ms default). Reject the
  dragged node's own descendants in `canDropTo` (`drop.isInto`).
  Customize lifted drag visuals with `MzProxyDecorators.elevated`,
  `MzProxyDecorators.elevatedWith(...)`, `MzProxyDecorators.original`, or
  `MzProxyDecorators.transparent`.
- The list's state (`MzSliver.of(context)`, a `GlobalKey<MzSliverState>`)
  exposes the drag state (`isDragging`, `sourceIndex`, `insertIndex`,
  ...), `moveItem`, `moveSection` and `cancelReorder`. The state makes its reorder machinery only while `reorder` is set.
- Giving or removing `reorder` mounts the rows again (each row's wrapper
  changes type, as with `addRepaintBoundaries`), so row state resets. To
  turn dragging off and on while rows keep their state, keep a
  configuration and flip `MzReorderConfig.enabled`: no row builds again.
- `rangeOf(index)` keeps a drag, a keyboard move and a screen-reader move
  inside a range of items (a tree node among its siblings); null keeps
  the whole list. `rangeOf` is asked once per drag, at pickup.
- The list has no kind rule of its own beyond pinning: a row may land
  next to a header. Keep rows among rows with `canDropTo`.
  A header lands only at a section boundary, whether it moves its section
  or moves alone (`headerDragMovesSection: false`); with a `canDropTo`, a
  header moved alone lands where the app allows, among rows too.

## Recipes

**Grouped list:** headers via `itemKindBuilder` (or `MzSliverGroup`),
`MzSectionDecoration.builder` for group colours, `MzListLayout(divider:)` for separators.

**Tree / tree-table:** one item per visible node; indent from the node depth
in the builder; expand and collapse by a new `dataVersion`; reparent with
`onReorder` (`drop.intoIndex`, with `allowDropInto`); keep expansion state in your data and handle arrow keys
(Left collapse, Right expand) in the row widget. For a tree-table, give
`MzTable` of `package:mz_table` an `MzTableTree`.

**Table:** `MzTable`, or `MzSliverTable` among other slivers, of
`package:mz_table`: columns, header and footer rows, and the cells that are
wide of the view left out. Both are one `MzSliver` inside.

**Chat / live feed:** `CustomScrollView(reverse: true)` for bottom-anchored
lists, or `scrollAnchoring: true` when inserting above the viewport.

## Internals

All files are under `lib/src/`. Each is its own library; `lib/mz_slivers.dart`
exports the public ones. Members one library lends another are public and
marked `@internal`.

| File | Purpose |
| --- | --- |
| `data/mz_sliver_item_kind.dart` | `MzSliverItemKind`: a row's role and group level |
| `data/mz_sliver_child_delegate.dart` | `MzSliverChildDelegate` and its builder and list forms |
| `data/mz_sliver_index.dart` | `MzSliverIndex` (internal): the kind, section and declared extent of every row, read once per new data |
| `layout/mz_sliver_layout.dart` | Layout strategies and the height-source interface |
| `layout/item_extents.dart` | `MzItemLayoutSink`, the one sink every layout writes (public), and the renderer's store behind it: per-item arrays, or places computed from the index (lists, regular grids), what the built-in layouts read in bulk (index, section space) and defer |
| `layout/item_places.dart` | Places computed from the index for lists and regular grids (internal) |
| `render/layout_transition.dart` | Animated layout changes (internal mixin) |
| `widgets/sliver.dart` | Public `MzSliver` widget, `MzSliverState` reveal/move APIs, `MzSliverHeader`/`Footer`/`Group`, `MzReorderableItemInfo` |
| `widgets/mz_sliver_element.dart` | Child manager (`MzSliverElement`): mounting, revisions, chunked / timed mounts, parking (internal) |
| `widgets/item_focus.dart`, `widgets/focus_hand_off.dart` | `MzSliverFocus`, pin-aware traversal policy, arrow keys, Tab order, focus hand-off on edits (internal) |
| `widgets/section_decoration.dart` | `MzSectionDecoration`, `MzSectionSpacing`, `MzSectionInfo`, `MzSliverPinning`, `MzSliverSkeleton` |
| `widgets/row_keeper.dart` | `MzSliverItemReuse` and parked/pooled row lifecycle (internal `MzRowKeeper`) |
| `widgets/mount_pacing.dart` | `MzMountPacing` and timed/chunked mount budgeting (internal `MzMountPacer`) |
| `widgets/extent_easing.dart` | `MzExtentEasing` and gentle estimated-extent easing state |
| `render/render_mz_sliver.dart` | `RenderMzSliver` and `MzSliverChildManager`: layout phases, hit test, semantics (internal) |
| `render/pin_chains.dart`, `render/sliver_reveal.dart`, `render/scroll_anchoring.dart` | Pinned header and footer chains, reveal / scroll to an item, scroll anchoring (internal mixins) |
| `render/sliver_painter.dart` | Section backgrounds, dividers, pinned bands, clipping, and drag painting (internal) |
| `debug.dart` | `MzSliverCounters` and debug clocks/guards |
| `render/render_parent_data.dart` | Per-child `MzSliverParentData` (internal) |
| `reorder/` | Reorder types, config, `drag_engine.dart` (drag state machine), `drop_geometry.dart`, handles, proxy decorators; `reorderable_item.dart` holds the per-item wrapper and drag session, `paint_state.dart` the drag's paint worker (`MzSliverReorderPaint`, internal), which the renderer holds only while reorder is on |

The renderer keeps per-item geometry in typed arrays (offsets, extents,
cross offsets) and finds the visible range by binary search. Data edits
patch those arrays in place (splice relayout); measurement changes apply
height deltas, and the renderer corrects the scroll offset by how far
the first row it kept from the last frame moved, so visible content stays
still.
