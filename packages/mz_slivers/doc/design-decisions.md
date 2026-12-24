# mz_sliver design decisions: row identity and group levels

<!-- not checked: names that are gone -->
This note records why `MzSliver` takes its rows the way it does since the
slot classes (`MzItemSlot`, `MzHeaderSlot`, `MzFooterSlot`, `MzSectionSlot`)
and their string ids were removed. The rules follow Flutter's own lists
(`SliverChildBuilderDelegate`, `SliverChildListDelegate`), so code written for
`ListView.builder` reads the same here.

## One delegate, three ways in

- `MzSliver.builder(itemCount:, itemBuilder:, itemKindBuilder:,
  itemExtent: | itemExtentBuilder:, findChildIndexCallback:)`, like
  `ListView.builder`.
- `MzSliver.list(children:)`, like `ListView(children:)`. Its children may
  be `MzSliverHeader`, `MzSliverFooter` and `MzSliverGroup` (a header, its
  rows, nested groups and an optional footer); the delegate flattens the groups
  into rows with kinds and levels once, as it is made.
- `MzSliver(delegate:)` with any `MzSliverChildDelegate`, like
  `SliverList(delegate:)`.

## Identity comes from the widget key, else from the index

A row's identity is the key of the widget its builder returns, as in Flutter.
After a data change the list finds a mounted row again:

1. through `findChildIndexCallback(key)`, when the row is keyed and the
   delegate has one;
2. else at its index, as `SliverMultiBoxAdaptorElement.performRebuild` keeps
   a child (`findIndexByKey(key) ?? index`). When the callback answered null
   for a keyed row, the widget the data builds there decides, as
   `updateChild` does with `Widget.canUpdate`: the same key keeps the row,
   its element and its state; another key means the row left, exactly as when the callback finds it nowhere: it is
   parked, hands its focus on, cancels its drag and frees its kept-alive
   place. A keyed row's check builds its index once; the row's content
   build then takes that widget, so a row that stays costs no extra build,
   and a row that left costs one (the new row's own build), as in Flutter.
   Unkeyed rows, and keyed rows of a delegate without a callback, keep their
   row wrapper at the index; a changed key there mounts the row's content
   again.

Keyed and edit-matched rows claim their new indexes first; rows kept by index
only take the indexes left free.

Why not ids: an id per row had to be read for every row on every reset
(100k `keyOf` calls), hashed for drag cancellation and interned by mz_table.
Keys are only read for the rows that are mounted or measured, and only when
the data says rows may have moved.

**Reuse and keys.** With a reuse pool (`itemReuse`), a pooled row is given
to another row of the same reuse key. Its wrappers stay; its content widget
goes to the pooled content element by `Widget.canUpdate`, as
`Element.updateChild` gives any child: content of another key (a
`KeyedSubtree` included) mounts anew, content without a key updates in
place. A key is the row's identity and its content's, one meaning, as in
Flutter; reuse never reads past it.

## Remembered heights move with their rows

Measured extents are stored by index. A data change moves them by the edit
chain, else by `findChildIndexCallback` (every measured row is looked up once:
bench E1), else they stay at their index. So a reversed list of measured rows
keeps exact extents, and a list without keys behaves like Flutter's.

## Groups from levels, not from section ids

`MzSliverItemKind` says what a row is: `item`, `itemAt(level)`,
`header(level:, pinned:)` or `footer(level:)`. Groups come from order and
levels, like headings in a document: a header at level L opens a group, a row
belongs to the nearest open header below its level, and a later header at L or
lower closes it. A footer closes the open group at its level; with none open
there it is a top-level footer and pins for the whole list.

- `item` joins the nearest open group. Rows after a header with no section of
  their own therefore belong to that header (they were top-level before); use
  `itemAt(0)` for a top-level row.
- `itemAt(L)` lets a group's own rows (and its load-more row) follow its
  sub-groups, which collection_view's grouped projections need.
- A level says two things of a header: where it stacks and which open groups it
  closes. `closes:` parts them: `header(level: 3, closes: 2)` stacks at 3 and
  closes the open groups from 2 on, for a pinned row that follows a nested
  group it is no part of. A footer has it too, so that it is not taken for the
  footer of that group.
- Levels cannot name a header that does not exist, so the "sectionId must name
  an earlier header" asserts are gone. New debug asserts: a footer closes a
  pinning header, levels are in 0..32767, and a builder row that returns an
  `MzSliverHeader` has a header kind.
- `MzSliverHeader(pinned: false)` replaces the section slot: a group that
  scrolls with its rows but still has a decoration, spacing and section drags.
- Footers have the same flag: `MzSliverItemKind.footer(level:, pinned:)` and
  `MzSliverFooter(pinned:)`, `true` by default (the footer pins). A footer
  with `pinned: false` scrolls with the rows but still closes its group: it is
  the group's footer for `MzSectionSpacing.beforeFooter` and
  `MzSectionDecoration.includeFooter`, and it may close a group whose header
  does not pin (a pinned footer still needs a pinned header, debug-checked).
  The index keeps such a footer in its section tables only (flags 0, section
  depth -2), never in the pin tables, so the pinning code skips it and a list
  without one pays nothing per frame. The `apply*` edits treat it as a group
  boundary, as they do section starts.
- The names stay `header` and `footer` (a `pinned(leading:)` kind was
  considered and dropped): a header opens a group and a footer closes one,
  whether or not they pin.
- A section ends at its last row: trailing rows of an outer group, or
  top-level rows after its footer or an `itemAt(0)` row, are not part of it
  (decorations, spacing and drop indicators).

Kinds are read back as values: `MzSliverIndex.kindAt` (internal) and
`MzItemExtentSource.kindOf` return
`MzSliverItemKind`. The index keeps no item levels, so an item reads as
`item`; headers and footers read with their level and pin flag, made from
the index's flags (a small object per header read, as a `Color` would be;
`itemAt` is a const constructor, so the index keeps no kind caches). The
built-in layouts read the index's typed tables
instead.

Section decoration, spacing, and drop-indicator builders receive
`MzSectionInfo` (`headerIndex`, `depth`, `itemCount`, `isInnermost`) via
`MzSectionDecoration.builder((section) => ...)`,
`MzSectionSpacing.builder((section) => ...)`, and
`MzReorderConfig.sectionDropIndicator`, not an id. One
parameter takes a value for every section or a builder, as
`WidgetStateProperty.all` and `.resolveWith` do. Section space is stored
per section (one entry per row with space before it), resolved once per
section as its start is read; a new builder on a rebuild is asked for the
sections on screen only, so a builder written in `build()` costs no more
than a value.

## Custom row kinds without slot subclasses

Subclasses of the slot classes gave an app three things. The new API keeps each
of them without subclassing a row type:

1. **Per-row reuse pools.** `MzSliverItemReuse(reuseKeyOf: (index) => ...)`
   gives each row a reuse key by index: the feature carries its own
   setting, as `MzMountPacing(placeholderBuilder:)` does. Rows with the
   same key share a pool; a null key opts the row out; without `reuseKeyOf`
   every row is in one pool (a private key no app `const Object()` equals). A pooled row given content of another key mounts
   that content anew (see above).
2. **Reorder rules that tell row kinds apart.** Every reorder predicate is by
   index: `canDrag(index)` and `canDropTo(drop)`, plus `rangeOf(index)`. A
   predicate reads the row's kind from the app's own rows, or from the
   delegate (`delegate.kindOf(index)`); without `canDropTo` the list compares
   kinds (`MzSliverItemKind`) itself, and `MzReorderableItemInfo.kind` reports the dragged
   row's kind.
3. **An extensible kind.** `MzSliverItemKind` is a final class with canonical
   values, not an enum, so roles can be added without breaking `switch`es in
   apps. Compare with `isItem`, `isHeader`, `isFooter` or `==`. A row type of
   the app's own (a card, a divider, a load-more row) is an `item` whose builder
   decides what it shows; the kind only says how the list lays it out and pins
   it.

## Drags and changed rows

A drag follows its rows when the list gets another `MzSliverIndex` instance
(`!identical`): as the renderer takes the new index, the controller finds the
picked row, the rows it moves, the gap and a drop sliding home again by their
identity, through the key each row built with (`findIndexByKey`). Only a
drag whose rows cannot be found (removed, or rows with no key) ends: at once when the row count changed, as a new configuration does, else on the next pointer event or the drop. A change of the row count alone no longer ends a drag. This replaces the hash of every id: a
fresh compile of equal rows keeps the drag, and so does a sort or a page that
moves the rows under it.

Data that changes before the list shows the change (a drop reported in the
frame the data changed, before the list builds) is the producer's to resolve,
from its own data: a drop carries indices, as Flutter's reorder callbacks do.
The list keeps no key of a row that is not mounted (it follows a drag by the
keys of its mounted rows, as `SliverMultiBoxAdaptorElement` follows its
children), so a drop names no keys (the 1.x `fromKey`, `beforeKey` and
`afterKey` are gone): the app maps the indices to its own keys.
collection_view holds the slot ids of the rows next to the gap as the drag
reports it (`onReorderUpdate`), so a tree whose projection is rebuilt while a drop slides
home still drops the row where it was shown, and drops nothing only when the
row is gone.

## mz_table's footer without a table header

With no table header (`showHeader: false` and no pinned top rows) the footer
used to name no section, and the index then anchored it to the nearest pinned
header before it: with sticky group rows, the last group's row, so the footer
pinned only while that group was in view. Nothing in mz_table asked for that
(the fallback was the index's generic rule, added before sticky groups
existed). The footer is now `footer(level: 0)` and, with no table header open,
a top-level footer: it pins for the whole table, as it does without groups.
`test/table/mz_table_view_pinned_rows_test.dart` pins it.

## No section widget of its own

<!-- not checked: names that are gone -->
`MzSliverSection` (a header, slivers and their collapse as one sliver) is
gone. Nothing in the repository used it after collection_view's groups moved
into one `MzSliver`, and Flutter has every part: `SliverMainAxisGroup`,
`PinnedHeaderSliver`, `SliverVisibility(maintainState:)` and `ExcludeFocus`.
Its one part of its own, a collapse that laid its child out again with the
last constraints it showed it with, was a stale layout rather than a feature.

## One drop report

Every committed drop, from a drag or from `moveItem` / `moveSection`, is one
`MzReorderDrop`: the moved items, the gap, its neighbours, its section, and
the row dropped into. `onReorder` receives it, as `SliverReorderableList.onReorder` receives one
move. The 1.x shapes are gone: `onReorderSection(from, count, to)` is
`indices.first`, `count` and `toIndex` of the drop, `onDropInto(from,
target)` is its `intoIndex`, and the deprecated `onDrop` and the per-row
replay of `onReorderItem(from, to)` were removed with the other deprecated
names (an app that logs one move per row replays the drop itself). A drop
into a row is reported through `onReorder`, and `allowDropInto` is what
turns it on. The controller had a five-way
choice per drop and two helpers that rewrote a section or a set as one-row
calls; it now has one.

## The app owns the drop policy

`SliverReorderableList` reports `onReorderStart`, `onReorder` and
`onReorderEnd`, and the app decides what a move means. `MzReorderConfig`
reports the same phases with the same names (`onReorderStart`,
`onReorderUpdate`, `onReorderEnd` and `onReorder`; a cancel is a move
without `onReorder`) and holds no grouping policy of its
own: with `onReorder`, a drag lands anywhere `canDropTo` and
`rangeOf` allow, except across pinned and unpinned rows (a pinned row
moves only with its pin chain). The geometry stays the list's: the gap,
section boundaries as positions, and the section block a header drags,
which lands between sections as its screen-reader moves do, and a header
dragged alone, which without `canDropTo` lands only at a section boundary
too (a gap between a header and its first row would take that section's
rows). The 1.x rule that items land only among items went with the
deprecated callbacks; an app keeps it with `canDropTo`.

## May it lift, may it land

A move asks the app two things, as a `Draggable` and its `DragTarget` do:
`canDrag(index)` before it lifts, and `canDropTo(drop)` for each place it
could land. The drop says everything about that place: between which
rows, in which section, or into which row (`MzReorderDrop.isInto`, with
`allowDropInto`). A pointer drag and a drop into a row ask `canDropTo`;
the keyboard and screen-reader moves ask it too, unless `canMoveTo(from,
to)` is given. Each way of moving asks exactly one predicate. `canMoveTo`
exists for lists whose key moves differ from where a drag may land: a
tree moves a row next to a sibling and past the sibling's expanded rows,
while its `canDropTo` keeps a drag from showing the row among them; one
predicate cannot accept that place for a key move and refuse it for a
drag. The four replaced five overlapping hooks (`canDrop(from, to)` per
hovered row and for key moves,
`canDropTo` per gap for pointer drags only, `canDropInto` per target),
whose answers could disagree. `rangeOf(index)` stays beside them: the
screen reader's "move to the start/end" needs the ends of a row's range
in O(1) per row it builds, which no yes/no answer per drop can give
without scanning the list, and a range of one row is what makes a row
not pick up.

The drag keeps its app answers for the drag in flight only, as
`SliverReorderableListState` keeps its `_dragInfo`: `rangeOf` is asked at
pickup and `canDropTo` once per place per drag, and the list's render object
is read from the list's state, not kept from a row's lookup. The
screen-reader move actions still read the list's first and last
draggable rows from one scan per data and `canDrag`: found per row as it
builds, they cost a table with semantics on two more `canDrag` calls per
row build.

## A drag's motion is one value

`MzReorderConfig.motion` (`MzReorderMotion`) holds the knobs that only the
example's option pages set: the pickup and gap animation durations and the
auto-scroll speed, with Flutter's defaults. They form one value, as
`MzSliverFocus` and `MzSliverPinning` do, so the configuration lists them
once in its diagnostics, and compares as one value. The configuration
itself has no `==` or `copyWith`, as `SliverReorderableList` has none: its
callbacks are new closures every build, so equality would never hold, and
the list compares the fields it builds with. The other rarely set
knobs stay where Flutter has them or where they read best:
`dragBoundaryProvider` and `onReorderStart` are `ReorderableList`'s names,
`semanticAnnouncementBuilder` is the accessibility hook, and
`dragSourceOpacity` belongs with `dragSourceMode`. The motion's durations are
checked when a list takes the configuration: a `Duration` does not compare
in a constant expression, and the checks kept both classes from being
`const` constructible.

## The list's state owns reorder

`MzSliverState` is the list's public face, as `SliverReorderableListState`
is: `MzSliver.of(context)` finds it from an item, and a
`GlobalKey<MzSliverState>` reaches it from above. It owns the reorder
engine, which it makes only while `reorder` is set, attaches while the
configuration is `enabled`, and disposes when the configuration goes away
or the state is disposed. The deprecated controller facade that
forwarded to the state is gone.

Rows read reorder through constructor arguments, not a listenable: a list
without `reorder` builds `MzItemRow` (stateless) per item, and a list with
it builds `MzReorderableItem`, which registers with the engine as
`_ReorderableItemState` registers with its list. Handles find their list's
active engine through `MzReorderScope`, an `InheritedWidget`; rows do not
depend on it. So flipping `enabled` builds no row (the engine's attach and
detach refresh the registered rows), and giving or removing `reorder`
changes the row widget's type, which mounts the rows again, as
`Widget.canUpdate` decides for any type change. That is the documented
contract of `MzSliver.reorder`; a configuration with `enabled: false`
keeps row state across the switch.

A row builds its content and then wraps it in its `IndexedSemantics`, the
order of `SliverChildBuilderDelegate.build`, so a `semanticIndexCallback`
that reads the built widget is answered in the same build. Under paced
mounting the fill-in sits outside the row and hands it the content or the
placeholder, so the row still decides its semantic index from what it
built, and no reporter widget is needed.

## Frame work outside a layout

A list does its work in its build and its layout. Two parts of it also
work at a frame boundary, and nothing else does (`test/lib_hygiene_test.dart`
holds the list, each with its reason):

- **Mount pacing** (opt-in, `pacing:`). Spreading mounts over frames is the
  feature: the row keeper's ticker, made by the list's `vsync`, asks for
  the next frame when off-screen relayouts, parked rows to release or
  placeholders to fill in wait for it. That frame's build and layout then
  do the work. The ticker follows the list's `TickerMode`, as an
  `AnimationController` does.
- **The enclosing scroll views of a reveal.** A reveal is recorded where it
  is asked and marks the list for layout. That layout moves the list's own
  viewport: a scroll offset correction, as `RenderSliverList` corrects an
  estimate, or an animation started with that frame as its start
  (`ScrollPosition.animateTo` moves nothing until its first tick). A layout
  must not move an enclosing scroll view: it took its offset for the frame
  before the list laid out, and its position would mark it for layout
  inside its own layout. So the enclosing scroll views scroll after that
  frame, in one post-frame callback, as `EditableText` shows its caret on
  screen after the frame that laid it out (`_scheduleShowCaretOnScreen`).
  A page around the list shows the item one frame after the list does.
  A correction moves the list's position without telling it, so the same
  step jumps the position to where it is: a position that moves other
  scroll views with its own (a `NestedScrollView`'s inner one, whose jumps
  collapse the outer header through its coordinator) then moves them as
  the reveal's jump would have (`ScrollPosition.ensureVisible` jumps).
  The same step makes the jump of a reveal without an animation that
  waited for a scroll which ended where the list cannot tell whether it
  may move (a fling that new rows settle ends inside its viewport's
  layout). An animated reveal starts there at once: an animation may.
