# Changelog

## 0.3.0

### Breaking changes

- Needs Dart 3.13 and Flutter 3.47.
- The default constructor of `MzSliver` is no longer `const`. It refuses a
  skeleton given twice as soon as the widget is created, as the other
  constructors do. Remove `const` in front of `MzSliver(...)`.
- `itemSectionBuilder` and `itemSectionEndBuilder` are removed, and so are
  `sectionOf`, `sectionEndOf` and `tellsSections` of `MzSliverChildDelegate`.
  `itemKindBuilder` alone tells the sections; for very long lists hand the items
  over as `itemRuns`.
- Every declared extent is known from the first layout, so the scroll range and
  jumps are exact. An `itemExtentBuilder` is asked for every item when the data
  is new. Set `dataVersion` with it: without one, every rebuild reads every
  item. Another `itemExtentBuilder` with the same `dataVersion` asks the items
  on screen again. If one declares another extent, all are read again and the
  first visible item stays in place.
- `MzSliverCounters.indexItemsCopied` is `indexItemsRead`, the items whose kind
  and extent were read one by one.
- `copyWith` of `MzReorderConfig`, `MzTreeItemInfo`, `MzTreeGuideHighlight`,
  `MzTreeGuides`, `MzSliverFocus`, `MzMountPacing`, `MzSliverItemReuse` and
  `MzSectionDecoration`: an explicit `null` clears, an omitted argument keeps, a
  wrong type throws a `TypeError`.
- The lines of `MzTreeGuides.rail` are 2.5 wide by default, as their rail was
  (`strokeWidth` was 2.0). Give `strokeWidth` for another width of both.
- `MzTreeGuides.color` is `null` until you name one, and the lines then take a
  color that shows on dark backgrounds too. A `MzTreeGuidePainter` reads
  `restingColor`, the color to paint, where it read `color`. Pass
  `color: Color(0x33000000)` for the former gray.

### Added

**Items and sections**

- `MzSliverItemRuns` with `itemRuns` (the kinds and extents by runs, so no item
  is read), `measuredItems` (items that measure although they declare an extent)
  and `MzSliverState.itemSpan`, which tells where an item is.
- `closes` of `MzSliverItemKind.header` and `.footer`: the level from which the
  item ends the open sections. Moving a section down stops before a footer that
  ends all of them, and a drop behind a footer without a section names the
  section that is open there.
- `MzTreeGuideRowPainter`, which paints `MzTreeGuides` beside the rows of a
  render object that lays out and paints its rows itself, as `mz_table` does.

**Dragging, focus and keyboard**

- `MzReorderableItemInfo.pickupOf`, which tells a recognizer inside an item
  whether a press there moves the item, and whether by a long press or, on a
  drag handle, as soon as it moves (`MzItemPickup`).
- `MzSliverState.rekeyItems`: a drag goes on when its items get other keys.
- `MzDismissIntent`, which a list or table sends on `Escape` to the `Actions`
  around it before it clears its selection, so that something open beside it can
  close first. The nearest thing around the focus comes first: a menu in a row
  before the detail beside the list.
- `MzEscapeHandler`, which hears `Escape` before the focused widget does, for a
  drag or another thing under way without a focus of its own.
- `MzSliverFocus.isItemNode`, which tells the focus of an item from that of a
  control inside one. With it the controls of the items keep their Tab stops
  beside the one that `tabStop` gives the items.
- `MzSliverState.revealPage`, which advances or reverses by exactly one visible
  page below pinned headers.
- `MzMenuFocus`, which claims keyboard focus when a menu opens, handles arrow
  navigation, and restores focus when it closes.

**Semantics**

- `semantics` and `semanticsId` of `MzSliver` and `RenderMzSliver`, and
  `semantics` and `semanticsIdentifier` of `MzDragHandle` and
  `MzOverlayDragHandle`. A resolver is called only while semantics are on, also
  when they are turned on later, and never as a row is built.
- `MzSliverSemantics`, which gives the slivers below it a resolver (`merge`,
  `of`, `maybeOf`, `scopeIdOf`, `wrap`), with the targets `MzSliverViewTarget`
  and `MzSliverDragHandleTarget` of `MzSliverSemanticTarget`.
- For packages that build on this one: `MzSemanticsResolver<T>`, whose
  `identity` tells when a resolver written inside `build` is the same one,
  `mzMergeSemanticsProperties`, `mzApplySemanticsProperties`,
  `MzLazySemanticsMixin`, `MzSemanticsAnnotation<T>` and
  `MzSliverSemanticsAnnotation<T>`. `MzSliverSemanticsResolver` is a
  `MzSemanticsResolver<MzSliverSemanticTarget>`.

### Changed

**Speed**

- Each row wrapper (`MzItemRow`) now mounts as a single element and render
  object (fusing keep-alive, repaint boundary, semantics, and drag/reorder
  wrapping), cutting row-mount and scroll overhead across lists, grids, and
  tables.
- Rows fully hidden behind pinned headers are culled during paint and hit
  testing, avoiding wasted work for covered items while preserving sticky
  transitions.
- A masonry of a million tiles that measure, or share one height, places only the
  tiles near the view, as it mounts and as tiles are added, and a jump far away
  in it places its tiles a run of columns at a time: a third less time per
  frame.
- With `MzMountPacing(firstLayoutFrames:)` a first frame that also mounts pinned
  headers takes fewer rows, and the frames after it share those.
- A jump far past the measured rows ends in one frame, whatever the difference
  between the estimate and the rows. It used to stop with "exceeded its maximum
  number of layout cycles", or with an empty view.

**Dragging, focus and motion**

- An item that is held is picked up also when items arrive or go above it
  meanwhile, as long as it stays under the finger.
- Items that a scroll brings in during a drag make room as the others do.
- `Escape` that ends a drag goes no further, also while the key is held: the
  focused widget no longer hears it, and a dialog around the list stays open.
  `Escape` in a dialog that only its buttons close no longer closes a detail
  behind the dialog.
- A drag of a row that is taller than its list scrolls towards the edge that the
  pointer is at. It threw "Drag target size is larger than scrollable size" in
  debug mode.
- Nothing in the package animates while the platform or
  `MediaQuery.disableAnimations` asks for no animations: the glow of tree
  guides, layout transitions, rows that make room, drops and reveals. A change
  of the setting counts at once.

**Pinned headers and footers**

- A header or footer pins as long as any space is left for other items, beside
  everything that is pinned in front of the list. A list that shows nothing pins
  none.
- A pinned header loses the state of its widgets when its list leaves the view.
- A revealed item ends right beside the footers that are pinned there at the
  end, also where the footer of the next section takes the place of the last
  one.
- Screen readers no longer reach rows that lie wholly behind pinned headers or
  footers. Rows shown in part, and those just out of view, stay reachable.

**Errors**

- A row whose kind or extent callback throws, or gives an extent that is not
  finite, no longer leaves the list broken. The error is reported once per pass,
  with the first row and the number of rows, and the rest of the list shows.
- An error while a drag picks up an item ends the drag cleanly, and
  `revealIndex` also completes while its scroll view has no offset yet.

### Fixed

**Rows that moved, were missing or overlapped**

- `MzSliverTreeGuidesController` now caches static branch shaders across scroll
  frames and clears/disposes cached shaders cleanly on `detach()` and
  `dispose()`; `RenderMzSliver` traverses child buckets with direct loops
  without per-frame iterator allocations.
- Items on screen moved when extents above them changed, and when rows were
  replaced in the same frame as a scroll past them.
- Measured rows inserted next to the top of the view moved those after them by
  an estimate. They move them by their extents now, as in `SliverList`.
- The view moved when a list lost rows, or its rows measured lower, while the
  list after it grew in the same frame.
- Rows in view were not built for a frame or longer, such as a masonry column
  that started blank, when a jump changed the estimate of the rows not measured
  yet, or in a parent that takes no scroll correction (`SliverCrossAxisGroup`,
  `SliverConstrainedCrossAxis`). Rows move far less by themselves there, and
  hold their place when a pinned header returns in a large scroll step.
- Rows did not keep their place when new data arrived while `scrollAnchoring`
  was off, and a jump made in the same frame as a change did not hold.
- A view past an end that came up, for example after a jump over rows that turn
  out lower, shows the last rows at once. A finger that holds the view past the
  end keeps it there while the list lays out again.
- A change of the data while a scroll ended threw "mutated in performLayout",
  and rows overlapped as an overscroll sprang back.
- A row behind hundreds of rows without a height did not show, nor did a tall
  tile of a grid with its own `SliverGridDelegate`.
- A kept-alive item was laid out with the values of another one after a change
  of the data.
- A list with `extentEasing` inside a `SliverMainAxisGroup` left the slivers
  after it out of account.

**Masonry**

- Tiles overlapped or were missing after an insert, and a masonry turned blank,
  or lost most of its scroll extent, when its data changed after a long scroll,
  for example through a filter.
- A jump far away during a drag froze the app for seconds.
- The tiles on screen keep their columns as tiles above them are measured, and a
  drag shows the tiles where the drop leaves them, including section ends in
  grid and masonry drag previews.
- A masonry failed with a `RangeError` when it got new data twice before it laid
  out. `visibleRange()` of a masonry, `itemSpan` of a pinned item and a reveal
  failed in the same moment; `visibleRange()` is `null` until the layout.

**Pinned headers and footers**

- `revealIndex` and `ensureVisible` with an `alignment` showed the start of a row
  that is taller than the view. They place it as `Scrollable.ensureVisible` does:
  its end at 1.0, its middle at 0.5.
- `revealIndex` left an item hidden behind pinned headers in a small view under
  a pinned app bar.
- Typing in a text field inside a pinned header no longer scrolls the list to
  the top.
- A pinned header could be taken for the first item while deeper levels of
  headers were found on the way.
- A pinned footer flickered in small views with nested sections, and a header or
  footer that got smaller out of view did not pin again.

**Semantics and memory**

- On the web, a slider kept neither its identifier nor its value and bounds
  after a page transition that blocks actions for a moment, such as that of a
  `TabBarView`.
- A widget that Flutter still holds after its row is gone, such as the last text
  field, no longer keeps the whole list in memory.

## 0.2.3

- **Capped animated long jumps (`maxAnimatedViewports`)**:
  - Added optional `double? maxAnimatedViewports` parameter to `MzSliverState.revealIndex`, `MzSliverState.ensureVisible`, and `RenderMzSliver.revealItem` (default `null`, backward-compatible).
  - When `duration != Duration.zero` and a jump exceeds `maxAnimatedViewports` viewports, silently shifts the scroll offset via `ViewportOffset.correctBy` to `maxAnimatedViewports` screens before the target and animates only the final stretch — cutting row builds by ~92% and keeping 10,000-row mixed-height animated jumps well inside the 120 FPS budget with `0.0 px` landing error.
- **Documentation & README polish**:
  - Upgraded public API dartdoc across all 32 `lib/` files to Flutter SDK documentation style with zero `dart doc --validate-links` warnings or errors.
  - Fixed the Codecov badge flag (`?flag=mz_slivers`) and updated stale `mz_sliver` references in `README.md`.

## 0.2.2

- **Tree guide hover, shrink & glow lifecycle fixes (`MzTreeGuides`)**:
  - Deferred `onGuideHover(null, null)` notifications via a coalesced post-frame flush when hover clears during `update()`, `onDataChanged()`, or `detach()`, preventing `setState() or markNeedsBuild() called during build` crashes in stateful listeners.
  - Reordered `RenderMzSliver.updateFrom` to assign `data = list.delegate` before updating `treeGuides` (and called `detach()` before `dispose()` on guide removal), eliminating `RangeError` crashes on simultaneous data shrink and tree-guide updates.
  - Added `0 <= idx < count` bounds guards on stale `pinnedCount` and `mountedChildren` scans in `_hasConditionalGlowTarget`.
  - Bounds-checked `activeIndex` against `itemCount`, reset `_sawConditionalGlow`, and re-synced the glow `AnimationController` on `onDataChanged()` so repeating glow tickers stop cleanly when a list shrinks or empties.

## 0.2.1

- **Tree guide shader lifecycle & performance (`MzTreeGuides`)**:
  - Cached static resting `Gradient` shaders keyed by `(gradient, viewportRect)`
    and disposed all transient per-frame active/hover/glow shaders in
    `try`/`finally` after clearing `Paint.shader`, as well as on `detach()` and
    `dispose()`.
  - Gated `MzTreeGuides.buildBranchShaders` so default in-line glow modes
    (`blurRadius == 0 && glowWidth == null && glowGradient == null`) and custom
    `MzTreeGuides.painter` callbacks skip wasted native shader allocations.
  - Eliminated per-row `MzTreeGuideDetails` allocations on built-in guide
    styles, reused pinned scratch buffers, hoisted the `_paintWithCorner` fast
    path out of closure allocation, and replaced per-segment `HSLColor`
    allocations in default comet color derivation with zero-allocation math.
- **Hover, hit-testing & multi-touch hardening**:
  - Updated hover targets automatically when scrolling under a stationary mouse
    cursor via per-cell `MouseTrackerAnnotation` enter tracking, and cleared
    hover state (notifying `onGuideHover(null, null)`) on `detach()` and when
    `itemCount` shrinks below the hovered index.
  - Evaluated child hit-testing before guide rails so interactive gutter widgets
    (chevrons, avatars) win taps, preserved transparent hit-through when neither
    child nor rail claims an opaque hit, made rail taps multi-touch and
    tap-cancel safe, and cancelled tap recognizers on `detach()`.
  - Offset `MzTreeGuides.hitTestLevel` ancestor columns by `anchorX` so
    `thread` and custom-`anchorX` trees hit-test accurately.
  - Narrowed `MzTreeGuides.needsPointerHitTesting` to `highlight?.traceOnHover`
    and avoided spurious repaints in `RenderMzSliver.data` when `dataVersion`
    and `treeInfoBuilder` are unchanged.
- **Glow ticker lifecycle & geometry fixes**:
  - Paused the internal glow `AnimationController` whenever the sliver is
    offscreen, empty, or fully clipped (`performLayout` and `paint`), prevented
    synchronous `markNeedsPaint()` during `paint()`, restricted
    `alwaysGlowWhen` scans to visible rows (+ pinned), and transitioned cleanly
    when `highlight.repeat` flips `true` to `false`.
  - Fixed horizontal rounded last-sibling elbow stem spike and cross-axis sign,
    aligned reversed-axis (`AxisDirection.up`/`left`) gap bridging, outer-halo
    clipping, and paint-space `glowAnchorRatio` (adding
    `MzTreeGuideDetails.isReversed`), and aligned pinned-child shader/offset
    and active-vs-hover logic with unpinned rows.
  - Clamped `MzTreeGuides.lerp` and `MzTreeGuideHighlight.lerp` outputs for
    overshooting curves (`t < 0` / `t > 1`), interpolated gradients and nullable
    stroke widths in null-endpoint `lerp` branches, added consistent dimension
    assertions across all named constructors, populated
    `MzTreeGuideDetails.level`, documented the JS-safe 30-level bitmask cap,
    and added value equality on `_BranchPulseTransform`.

## 0.2.0

- **Package name aligned with pub.dev (`mz_slivers`)** (`package:mz_slivers/mz_slivers.dart`).
- **Zero-widget paint-only tree & thread connector guides (`MzTreeGuides`)**:
  - Added `MzTreeGuides` (`.solid`, `.dashed`, `.rounded`, `.rail`, `.thread`,
    `.custom`), `MzTreeItemInfo`, `MzTreeItemInfoBuilder`, `MzTreeGuideStyle`,
    `MzTreeGlowDirection`, `MzTreeGlowEffect`, `MzTreeGlowEffectBuilder`,
    `MzTreeGuideGlowPredicate`, `MzTreeGuidePaintOrder`,
    `MzTreeGuideHighlight`, `MzTreeGuideDetails`, `MzTreeGuidePainter`,
    `MzTreeGuideTapCallback`, and `MzTreeGuideHoverCallback`.
  - Wired `treeGuides` and `treeInfoBuilder` into `MzSliver`, `MzSliver.builder`,
    `MzSliverChildDelegate.treeInfoOf`, and `RenderMzSliver` with a single
    lazily-allocated root controller and a zero-cost fast path when
    `treeGuides == null`.
  - Orthogonal `solid` / `dashed` + `cornerRadius` rounded Bézier elbows,
    seamless bridging across `MzListLayout.spacing` and `MzSectionSpacing` gaps,
    RTL mirroring, and pinned header / section card clipping.
  - Supports continuous resting/hover/active `Gradient` shaders, O(1) gutter
    pointer hit-testing (`onGuideTap`, `onGuideHover`), paint-only
    `Listenable? repaint`, and contained progressive path-traveling glow
    effects (`comet`, `trace`, `beam`, `pulse`, plus pure `effectBuilder`
    callback with zero `Canvas` boilerplate), interaction-driven by default
    (`repeat: false`) with optional conditional `alwaysGlowWhen`.
  - Added an interactive `Tree & thread guides` gallery page and `treeGuides` /
    `treeGuidesGlow` 120 FPS frame-gate benchmark scenes in `example/`.

## 0.1.0

Initial release of `mz_slivers` (renamed from `mz_slivers`).

- **Pure `package:flutter/widgets.dart` library**: zero `package:flutter/material.dart`
  imports in `lib/`, letting `mz_slivers` run in widgets-only, Cupertino, or
  Material apps without pulling in Material.
- **Widgets-only drag proxy & surface resolution**: `MzProxyDecorators`
  animates `PhysicalModel` / `PhysicalShape` (`ShapeBorderClipper`) with a
  const `Color(0x8A000000)` default shadow, resolves enclosing opaque surface
  colors from ancestors (`ColoredBox`, `PhysicalModel`, `PhysicalShape`,
  `DecoratedBox`) with platform-brightness fallback, and hosts the dragged
  proxy in a sliver-scoped `OverlayPortal` so Material children (`ListTile`,
  `CheckboxListTile`, `InkWell`) keep their `Scaffold` / `Material` ancestor
  even with `MzProxyDecorators.transparent` or when scrolled offscreen.

- `MzSliver`: one lazy sliver for lists, grids and masonry, dropped into
  any `CustomScrollView`. Rows are given as Flutter's lists take them:
  `MzSliver.builder` (like `ListView.builder`), `MzSliver.list` with
  `MzSliverGroup`, `MzSliverHeader` and `MzSliverFooter` (like
  `ListView(children:)`), or `MzSliver(delegate:)` with any
  `MzSliverChildDelegate` (`MzSliverChildBuilderDelegate(builder:,
  childCount:)`, Flutter's names). A row's identity is its widget's key, else its
  index; `findChildIndexCallback` keeps state and measured extents with
  mounted rows that move. A row the callback answers null for stays at its index while the widget built there has its key,
  as `SliverMultiBoxAdaptorElement` keeps it; another key there means the
  row left. Like `RenderSliverMultiBoxAdaptor`, the list keeps
  no key of a row that is not mounted: a new `dataVersion` re-estimates the
  heights of rows that are not mounted. A new delegate without a
  `dataVersion` is read again (its kinds, extents and order), as a
  `SliverList` lays out again for a new delegate; only an equal non-null
  `dataVersion` promises the same structure and skips the re-read. When fewer or
  shorter rows leave the view past the end of the new scroll range (no
  extent easing, not an overscroll the user made), the layout lands at the
  new end, as a viewport clamps to its new maximum extent.
  A drop names indices, not keys: map them to your own keys.
- Nested pinned headers and footers: `MzSliverItemKind` gives each row its
  role and group level, and headers and footers of every level pin
  (`pinned: false` to scroll). `pinning: MzSliverPinning(release:, clipRows:)`
  sets how pin chains let go. Lists without pinned rows pay nothing for them.
- Layouts: `MzListLayout` (spacing, declared extents, painted dividers;
  a layout paints its own decorations in `MzSliverLayout.paint`, given an
  `MzSliverPaintContext`),
  `MzGridLayout` (any `SliverGridDelegate`; `.count` and `.extent` like
  `GridView.count` / `GridView.extent`), `MzMasonryLayout` (columns from
  an `MzMasonryGridDelegate`: `MzMasonryGridDelegateWithFixedCrossAxisCount`
  or `MzMasonryGridDelegateWithMaxCrossAxisExtent`, like Flutter's grid
  delegates; also `.count` and `.extent`), or a custom
  `MzSliverLayout` (`computeLayout(itemCount:, items:, sink:)`, see
  `doc/custom_layout.md`). The sink is the renderer's own item store
  (`MzItemLayoutSink()` makes one to drive a layout in a test); a list
  and a regular grid leave places computed from the index in it, as
  `SliverGridRegularTileLayout` computes a cell's, and every other layout
  writes per-item arrays. A layout swap keeps the mounted rows;
  `layoutTransition: AnimationStyle(...)` animates it.
- Large lists: declared extents (`itemExtent`, `itemExtentBuilder`), lazy
  reads of the rows shown when the delegate says each row's section start
  (`MzSliverChildDelegate.tellsSections` and `sectionOf`,
  `itemSectionBuilder`) and, for pinned
  footers, the footer that closes it (`sectionEndOf`,
  `itemSectionEndBuilder`), as `SliverChildBuilderDelegate` is read: a new
  version reads the rows shown, so expanding a 50k-row group or a jump to
  the end costs the rows shown. Item reuse
  (`itemReuse: MzSliverItemReuse(reuseKeyOf:)`),
  skeletons for rows not built yet (`MzSliverSkeleton`), estimated-extent
  easing (`MzExtentEasing`), and opt-in mount pacing
  (`pacing: MzMountPacing(placeholderBuilder:)`), the one feature that shows a placeholder for
  a frame or more; `MzMountPacing(firstLayoutFrames:)` also spreads the
  rows on screen of the list's first layout over that many frames.
- Section looks: `sectionDecoration` (`MzSectionDecoration`, or
  `MzSectionDecoration.builder` per section, with `followsPin`,
  `followsDrag`, `borderOnTop`, `clipBehavior`, nested card ancestor
  containment, overall sliver self-clipping, and dedicated pinned
  corner-clip layers) and `sectionSpacing` (`MzSectionSpacing`, or
  `MzSectionSpacing.builder`), as `WidgetStateProperty.all` /
  `.resolveWith`. Section space is stored per section, and a builder written
  in `build()` re-resolves only the sections on screen.
- The list's state, `MzSliverState` (`MzSliver.of(context)` from an item,
  a `GlobalKey<MzSliverState>` from above, as `SliverReorderableListState`
  is reached): `revealIndex` and
  `ensureVisible` reveal an item between the pin chains and complete when
  it has landed, also when asked during build or layout; `visibleRange()`
  gives the items shown; `moveItem`, `cancelReorder` and the drag state; `scrollAnchoring` keeps visible rows
  still when rows are added above; `focus: MzSliverFocus(...)` sets
  pin-aware keyboard traversal.
- Drag reorder, opt in with `reorder: MzReorderConfig(onReorder:)`, which
  gets every move as one `MzReorderDrop` (with `onReorderStart`,
  `onReorderUpdate` and `onReorderEnd`, as `SliverReorderableList`
  reports): drag handles (`MzDragHandle`,
  `MzDragHandle.longPress`, `MzOverlayDragHandle`), drop into rows for trees
  with spring-loaded hover expand (`onDropIntoHover` /
  `MzReorderMotion.dropIntoHoverDuration`), section-matched drag proxy/ghost
  visuals and section-inset drop indicators (`MzSectionDropIndicator`),
  `MzProxyDecorators` (`.elevated`, `.elevatedWith`, `.original`,
  `.transparent`), auto scroll, Escape to cancel and screen reader actions.
  Rules: `canDrag(index)` and one `canDropTo(drop)` for every place a drag,
  a key or a screen reader may land a move, between rows or into one (null:
  anywhere except across
  pinned and unpinned rows), `canMoveTo(from, to)` when the keyboard and
  screen-reader moves follow another rule (a tree moving a row past an
  expanded sibling), `allowDropInto` for trees, and `rangeOf` to
  keep a drag among siblings; `motion: MzReorderMotion(...)`
  for displacement and timing; a handle's `cursor`.
- Diagnostics: `MzSliverCounters` counts rows built, mounted, reused and
  parked, layout passes and index copies.
- Flutter 3.41.7 / Dart 3.11.5 or later; no dependency besides Flutter.

The cheap cell widgets `MzText` and `MzDeferredEditor` are in mz_table.
Callers of the workspace's earlier internal versions: see
`documentation/planning/api-2-0-migration.md` in the repository.

### Behaviour changes

- A reveal (`revealIndex`, `ensureVisible`, `showOnScreen`) moves the
  list in its next layout: a scroll offset correction, which no scroll
  notification reports (as `RenderSliverList` corrects an estimate), or,
  animated, `ScrollPosition.animateTo` started in that layout with that
  frame as its start. No private ticker waits for the next frame any more,
  so a reveal in a list under `TickerMode(enabled: false)` ends after its
  frame. The scroll views around the list follow after that frame, as
  `EditableText` shows its caret (a page shows the item one frame after
  the list does). A reveal past the items marks the list for layout, which
  reveals the item if its new data has it.
- An arrow key that moves the focus to a row not built yet (or still a
  placeholder of mount pacing) reveals the row and focuses it in the next
  frame's layout, which mounts it: rows build only in layout, as in
  Flutter's lists. Until that frame the focus stays where it was, and a
  key pressed before it moves on from the row it goes to.
- `MzReorderConfig` reports `onReorder`, `onReorderStart`,
  `onReorderUpdate` and `onReorderEnd` (`ReorderableListView`'s names; a
  cancelled move ends without `onReorder`). It has no kind rule (a drag
  lands anywhere `canDropTo` and `rangeOf` allow, except across
  pinned and unpinned rows; a section a header moves, and a header dragged
  alone with no `canDropTo`, still land at a section boundary) and no
  per-item replay.
- `MzReorderConfig.rangeOf` is asked once per drag, at pickup, and kept
  for that drag only.
- Debug builds check an unannounced change of the row structure on the
  rows on screen only, at any item count (there is no size limit).

- `MzSliver.of` and `maybeOf` return the list's `MzSliverState`.
- Giving or removing `reorder` mounts the rows again (a row's widget type
  changes, as with `addRepaintBoundaries`); flipping
  `MzReorderConfig.enabled` keeps them and builds none. A list without
  `reorder` builds a stateless row per item and makes no reorder engine.
- A row builds its content first and wraps it in its `IndexedSemantics`
  (as `SliverChildBuilderDelegate.build` does), in the same build.
- Reveal (`MzSliverState.revealIndex`, `ensureVisible`,
  `showOnScreen`) moves nothing where it is asked. This list's next layout
  or the start of the next frame, whichever comes first, makes its first
  move, so the item shows in the same frame as before. Right after a call
  between frames, the scroll position has not moved yet.
- Reveal follows the list's `TickerMode`, as its scroll animation does. In
  a hidden route a reveal that needs a move still lands in that frame's
  layout; one that needs none ends once the list is shown.
- An index past the items, asked as the tree builds with the data that
  brings it, still reveals the item in that frame's layout. Its future
  completes at once, as the docs say, and it no longer ends the reveal in
  flight unless that layout reveals it.
- A reveal makes as many corrections as its rows need (no cap of four):
  it goes on while each pass measures or reads new rows, and measures the
  rows the corrected pass shows in the pass that corrects. Reveals over
  rows whose estimates are far off now land exactly.
- Consolidated `lib/src/` from 41 to 30 files (-27%, 14,465 → 14,350 code
  lines, 0 public API changes) and fixed five bugs: deferred `crossExtentOf`
  reads, horizontal masonry reorder axis handling, section-drag
  `currentTarget` tracking, `arrowKeyTraversal` toggle remounting, and an
  O(N²) focus search. Verified on Flutter 3.41.7 across all unit/golden
  tests and Chrome 120 FPS release gates (JS & WASM, headless & headed GPU,
  1k/10k/1M rows: 190/192 PASS, 0 FAIL, 64/64 O(1) mount scaling PASS).
- Hardened across 12 independent blind-QA rounds (**93 confirmed bugs fixed**
  with regression tests, 2,265 passing tests, 0 failures, 0 leaks, 0 public API
  additions), covering deferred masonry multi-frontier placement, loose
  header/footer and lazy-index section boundaries, nested pinned reveal
  convergence (`SliverConstrainedCrossAxis` / `SliverCrossAxisGroup` included),
  mid-drag shrink/prepend/pacing/GlobalKey transitions, constant
  `MzSectionSpacing` refreshes, and RTL/horizontal reorder geometry. Re-verified
  with full release gate (22/22 PASS) and Chrome 120 FPS JS headed GPU
  (`scroll` 2.63 ms, `grouped` 2.81 ms, `grid` 3.13 ms, `expandTop` 3.02 ms;
  0 frames over 8.33 ms).
- Reorder & section decoration polish:
  - Added `MzProxyDecorators.elevatedWith(...)` (transparent fill + shaped
    elevation shadow for rounded grid/masonry tiles and cards with no white
    rectangular corners) and `MzProxyDecorators.transparent`.
  - Fixed `MzSliverDivider` painting during reorder drags (both LTR and RTL):
    hidden drag sources no longer paint stationary phantom dividers, and
    displaced row dividers repaint smoothly in lockstep with row animations.
  - Unified `MzSectionDecoration.builder`, `MzSectionSpacing.builder`, and
    `MzReorderConfig.sectionDropIndicator` onto `MzSectionInfo` (`headerIndex`,
    `depth`, `itemCount`, `isInnermost`) with a single `margin` property where
    `0` on any side stays flush with the sliver edge.
  - Folded `MzLongPressDragHandle` into `MzDragHandle.longPress(...)` (adding
    `supportedDevices` parity), deduplicated `MzProxyDecorators` internals, and
    added `MzSliverDivider.copyWith` / `lerp`.
- Full pinned-band row clipping:
  - `MzSliverPinning.clipRows` now defaults to `true` and clips scrolling rows
    (and hit testing) cleanly at the inner edges of held pinned headers and
    footers using a single hardware `ClipRectLayer` (replacing the old 1px
    edge/seam `ClipPathLayer`), so scrolled items never bleed behind
    transparent, rounded, or margined pinned headers. Pass
    `MzSliverPinning(clipRows: false)` to opt out for translucent/frosted-glass
    headers.
  - Nested receding pinned headers/footers clip cleanly beneath shallower
    pinned ancestors during push-off, and `MzSectionDecoration(includeHeader:
    true)` / `includeFooter: true` decorations stay visible behind their own
    pinned header/footer while clipping under shallower pinned ancestors.
  - Added `MzSectionDecoration.followsPin` (`false` by default): keeps a
    section's decoration borders and rounded corners permanently anchored to
    its pinned header/footer while rows scroll and clip cleanly inside (using
    a tightened rows clip and a single reused `ClipRRectLayer` only for the
    row crossing rounded corners when `includeHeader`/`includeFooter` is
    `false`).
- Extreme interactive Senior-QA hardening (32 cross-feature bugs fixed with 19
  new regression tests and an all-features interactive `PlaygroundPage` in the
  example gallery):
  - **Pinning, decorations & dividers:** guarded `paint()` and `_rowsClipRect()`
    against `ArgumentError` when `constraints.overlap > paintExtent`; prevented
    `followsPin` + `MzSectionSpacing` from slicing pinned headers/footers or
    popping across spacing gaps; clipped `MzListLayout` dividers inside rounded
    section cards, skipped loose headers/footers and `sectionSpacing` gaps, and
    honored layout cross-axis padding (LTR/RTL); fixed reversed-axis corner
    radius mapping and pinned-footer clipping symmetry in `cornerClipFor`;
    matched hit-testing to receding nested pin clips and `followsPin` tightened
    row clips; tracked actual pushed-off `activeLeadingExtent`; preserved
    `ClipRRectLayer` reuse when `!hasPinnedItems`.
  - **Layout, scroll, anchoring & lifecycle:** forced fresh content builds for
    unkeyed rows across structural changes even when `revisionOf` matches;
    eliminated spurious `oldPaintExtent - newPaintExtent` jumps in
    `MzLayoutTransition` on reversed axes; clamped `MzExtentEasing` scroll
    offset when total extent shrinks at the end; preserved `MzScrollAnchor`
    across multiple data updates in one frame; honored `AutomaticKeepAlive` on
    pinned headers and footers; anchored mount-pacing resizes on the first
    visible real row; prevented lazy `itemSectionBuilder` reads from driving
    scroll offset negative.
  - **Reorder & focus:** refreshed mounted `MzReorderableItem` wiring when
    toggling `MzReorderConfig.enabled`; allowed 1-D `MzDropGeometry.insertIndex`
    to return to the source's own slot (`displaceDuringDrag: false` and
    variable extents); guarded `MzDragHandle` on non-draggable items so it never
    steals scroll gestures; fixed drop-slide landing for downward section moves
    and reversed-axis off-screen fallbacks; preserved RTL `Directionality` in
    `MzDragProxy`; resynced mid-drag viewport resize/layout swaps and config
    changes (`sectionDropIndicator`, `dragSourceMode`, `canDropTo`/`rangeOf`);
    reset stale `_dragging` on unpark; mapped screen-reader reorder action
    labels to horizontal and reversed axes; read lazy items in `draggableIn`;
    guarded `MzSectionDropIndicator.paintSection` on thin clamped rects;
    prioritized pinned footers in `itemUnderMiddle`; fixed intra-item vertical
    focus traversal, nested `Scrollable` reveal, cross-scope focus moves, and
    backward hand-off scans.
- Enterprise hardening, performance, memory & code-size audit (2026-12-03):
  - **Reliability & memory leaks (P0/P1/P2):** propagated live
    `MzReorderableItemInfo` and `MzSliver.of` into lifted drag proxies via
    `MzDragProxyScope`; guarded every reorder user callback against re-entrant
    cancellation/disposal; hardened release-mode `toImageSync` capture; fixed
    synchronous `cancelReorder` `MultiDragGestureRecognizer` disposal,
    immediate `OffsetLayer` / `BoxPainter` / empty-sliver clip-layer release,
    `MzRowFocus.forget`, stale `_version` retention, `_ItemPool._byKey`
    pruning, and `drag_engine.dart` callback-retention tear-off comparison
    (`identical()` → `==` in `_cleanupDrag`); fixed tight-viewport pinned
    header/footer overlap clamping, zero-extent mount caps, `KeepAlive`
    recovery, pre-paint hit-testing, single-line `TextField` Up/Down
    `arrowKeyTraversal`, 4-axis horizontal/reverse focus traversal, same-frame
    focused `KeepAlive`, bounded lazy focus hand-off scans, and `.builder`
    `copyWith` on `MzSectionDecoration` and `MzSectionSpacing`.
  - **Performance & code size:** added `ClipRectLayer` batching, 0-clip padded
    cards, cached border splitting, O(depth) section painting, O(1) section
    spacing lookup, O(log N)/O(1) reorder section queries, 120 Hz drag proxy
    position decoupling, batch layout cut application, masonry frontier cap,
    and buffer shrink-on-empty; switched all barrel exports to explicit `show`
    lists (0 public API changes); ratcheted code size downward (`16,452 →
    16,171` lines, `-281` net across all 5 folders); added `mz_slivers` web
    bundle-size baseline gate (`bare`: 443.7 KB gz JS / 454.9 KB gz WASM,
    51–53% smaller than full gallery, shrinking another `-0.1%..-0.2%` after
    dead-code cleanup).
  - **Coverage, tests & verification:** reached **99.74%** line coverage
    (`9,149 / 9,173` lines; **23/29** files at `100.00%`); consolidated core +
    example test suites **-68%** in file count (`62` `mz_slivers` + `7`
    `example` files, running 14–33% faster: **2,442** core + **8/8** zero-skip
    macOS goldens + **131** solo perf + **144** example + **5,278** downstream
    `mz_table` tests — **8,003 passed, 0 failed**, `LeakTesting` active);
    verified live desktop + mobile touch (`390×844 @2x`) Chrome QA and
    `BouncingScrollPhysics` / `NestedScrollView` / `TabBarView` /
    `RefreshIndicator` / `PageView` integration tests (**0 defects**); Chrome
    120 FPS headed GPU gates **32/32 PASS** JS (0 frames > 8.33 ms at 10k & 1M
    rows), **32/32 PASS** WASM + **16/16 O(1) 1M-vs-10k scaling PASS**, new
    `sectionDecoration` / `sectionSpacing` / `masonry` (+ `@light`) scenes
    **20/20 PASS** + **8/8 O(1) scaling PASS** (**0 / 17,764 frames >
    8.33 ms**), and steady-state scroll worst < 8.33 ms across all 5 100k rich
    profiles; calibrated Chrome heap soak **PASS** (125 cycles, 0 surviving
    probes across all 10 categories).
  - **Bundled AI skills (Dart `skills` CLI 1.0):** upgraded
    `mz-sliver-lazy-layouts` (progressive-disclosure `SKILL.md` + 5
    `references/` covering all 67 public exports) and added a dedicated
    `mz-sliver-custom-layouts` skill (`SKILL.md` + `layout-contract.md` +
    `recipes-and-testing.md`) for authoring custom `MzSliverLayout` subclasses,
    both verified identically via `tool/verify_package_skills.py`.
  - **API health & Flutter SDK idiom polish (2026-12-03):** forwarded
    `revisionBuilder` on `MzSliver.builder`; added `copyWith` on
    `MzReorderConfig`, `MzReorderMotion`, `MzSliverFocus`, `MzSliverPinning`,
    `MzMountPacing`, and `MzSliverItemReuse`; preserved `StatefulWidget` state
    in `MzDragSourceMode.hidden` via renderer/semantics hiding; made
    `MzSliverPaintContext.paintedItems` a cached unmodifiable view safe for
    nested iteration; refined `MzDragHandle` cursor (`grab` on draggable rows,
    `grabbing` while dragging, default on non-draggable rows/pinned footers);
    added release-mode `moveItem`/`moveSection` mid-drag guards, re-entrant
    `canDropTo` cache guard, `MzReorderDrop`/`MzReorderEnd` constructor
    asserts, live `MzMountPacer.settings` duration validation, and
    `layout.shouldRelayout` check in `MzSliverElement`; flattened
    `debugFillProperties` to idiomatic SDK cascades and replaced raw pin-flag
    / magic constants with named helpers.
