# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## 0.2.0

### Breaking changes

**Reading a collection**

- `CollectionController.visibleItems` is an `Iterable`, as `items` is, and
  neither copies the items any more. Use `visibleItems.toList()` to read by
  index, or to change the collection while going through them.
- `items`, `visibleItems`, projections, totals and searches
  (`CellSearch.collection`) follow one order, the one on screen: child sections
  before the items of a section itself, and a parent of a tree right before its
  descendants. `items.first` and `items.last` are the first and last row also in
  item trees and next to items without a group.
- The numbers of `sourceRankOf` tell the order only; they are no longer
  consecutive.

**Open and closed groups**

- `CollectionController` keeps what was opened and closed for groups and tree
  branches that are shown, hidden by a filter or not loaded yet, so the order of
  loading, sorting, filtering and rebuilding no longer matters.
  - Group ids name their grouping option: `status:open/priority:high` instead of
    `open/high`. Build them with `CollectionController.groupIdFor(['open',
    'high'])` and read their keys with `CollectionController.groupKeysOf(id)`.
    Saved states with the old ids are still read. A loader of one group's items
    gets the same ids: send `groupKeysOf(id)` to a server, not the id.
  - `setAllExpanded` and `collapseToLevel` also hold for groups that load later.
  - A branch closed while a filter opens the branches of its matches stays
    closed when the filter ends.
  - `setExpanded` throws an `ArgumentError` for an id that cannot name anything
    in the collection.
  - `CollapseSnapshot.hasExpandedIds` is removed. A captured snapshot has a
    version and records decisions, not a list of closed nodes.
- `isExpanded` and `isBranchExpanded` answer for a group or branch that a filter
  hides, and for an item without children, what it is once they show: `true` in
  a collection that starts open. They said `false`.

**Selection**

- `CollectionController.selectAll` selects the items held now, not the ones that
  load later. For every row of the query, loaded or not, call
  `SelectionManager.selectAllExcept`; only that makes a scope `isInverted`, and
  it ends when a remote filter asks for other rows. To take a view of a large
  selection without a key per row, ask `CollectionController.keysLeftOut`.
- `CollectionController.clear` drops the ticks of its own items only. Other
  collections and scopes of a shared `SelectionManager` keep theirs. To empty
  the whole selection, call `selection.clearAll()` as well.
- A key goes with its item. Deleting items, also by a key that is not loaded,
  takes them out of the selection, and so does a refresh that no longer has
  them. A key left out of every row of the query stays left out through a
  refresh or `restoreState`.

**Filters, sorts and groups**

- `setAll`, `addAll`, `removeAll` and `replaceAll` of a `Filter` take values of
  the filter's type, so a wrong one is an error of the compiler. They are
  extension methods (`FilterValues`).
- `Filter.test`, `valueFromJson` and `onChanged` are getters, no longer fields.
  `Filter.adoptClosuresOf` takes those of another filter and keeps the values.
- A `Filter` whose values are not text, numbers, booleans or dates needs the new
  `valueFromJson` to restore them from a saved snapshot. Such values, for
  example enums, used to disappear silently after an app restart; restoring them
  without it now throws a `StateError`, after everything else of the snapshot is
  restored.
- `label` of a `SortOption`, `SortValue`, `GroupOption` and `Filter` is never
  null. It is the `id` when none was given, also after `copyWith(label: null)`.
- `copyWith` of `PageError`, `SortOption` (and its subclasses, including
  `ComparatorSortOption.secondaryComparator`), `Filter`, `CollectionSnapshot`,
  `NodeLink` and `Node` clears a nullable field when passed an explicit `null`
  (`pageError.copyWith(onRetry: null)`), keeps it when omitted, and throws a
  `TypeError` for a value of the wrong type. `PageRequest` and `EdgeState` keep
  their explicit `clear*` flags.
- A state in a URL (`toQueryString`) survives a router that takes the query
  apart and writes it again. A comma or backslash inside an id or a value has a
  backslash before it (`%5C%2C`). Addresses of 0.1 are read as before, but for a
  single id with a comma in it (`selected=a%2Cb` names two ids now), two
  backslashes in a row (they are one now) and the text `\0` (it is `null` now).
- Declared sections stand first on a level without a group sort, in the order
  they were declared in, whatever they hold. The empty ones stood after the
  others, so a section moved with its first and last item. Give the group a
  `sortOption` for another order.
- A declared section belongs to the options that group when it is declared:
  sections of the statuses are not there while the teams group, and are again
  once the statuses do. They stood among the teams.
- `GroupInfo.totalCount` is the declared number of items of a section until its
  last page has come (`declareSection(values, totalCount: 57)`), and the items
  that are there from then on. `group.node.flattenedLength` is the number of
  loaded ones. Nothing changes without a declared number.

- Equal numbers have one group key: rows with `1` and `1.0` from JSON are in one
  section, and `declareSection([1])` is the section of both. The key of a whole
  double is `1` on every platform, as it was in JavaScript, and no longer `1.0`.
  State that you saved with such a key needs the new one, or a `keyBuilder` that
  gives the former.

**Search**

- `CellSearch` matches every pattern without backtracking. It finds what Dart's
  `RegExp` finds, and no pattern freezes the app any more: nested repeats such
  as `(\d{1,3}\.){3}\d{1,3}` work again, and `^(a|aa)+$` is done at once. A
  group with flags, `(?i:a)`, also finds what `RegExp` misses. Named groups,
  `(?=a)`, `(?!a)`, `(?<=a)` and `(?<!a)` work as before. Two kinds of patterns
  are refused now, with a `patternError` that says what to change:
  - those that refer back to the text of a group: `(\w+) \1`, `(?<n>a)\k<n>`;
  - those whose counted repeats have more than 10,485 steps when they are
    written out, such as `\w{1,5000}`. Use a lower count, or none: `\w+`.

**Pages, filling and export**

- Removed `Paginator.ignoreError`. A failed page is in the state of its edge
  (`EdgeState`), and `PageError.onRetry` loads it again.
- The pages below a group or an item of a tree are those of
  `PaginationEdge.node(id)`. An item called `trailing` no longer shares them
  with the end of the list. For any other id nothing changes.
- `fillSeries<T>` continues the values of any type and returns the same type:
  numbers step in decimals (`[0.1, 0.2]` -> `[0.3]`), dates keep their time of
  day and UTC and step across daylight saving changes. A date of a class of your
  own is continued with its own `add`, and repeats where that gives another
  class. Texts continue as before.
- Removed `rowsPerSlice` from `ExportGrid.toXlsxAsync`. It works in slices of a
  few milliseconds and no longer blocks at the end.

### Added

**Settings and queries**

- `CollectionController.reevaluate()`: filters, sorts and groups all items again
  and reads the parents of a tree again, for a query whose closures answer
  differently now. Filter values, the selection and what is expanded stay.
- The settings of a `CollectionController` can change while it lives.
  `defaultPageSize`, `dataLoader`, `sliceThreshold`, `sliceBudget`, `yieldSlice`
  and `revisionOf` can be set, and `setTree` nests the items or lets them lie
  flat. Running loads, undo steps and changes that are being saved go on.
- `CollectionController.collapseToLevel`, `setBranchExpanded` and
  `isBranchExpanded` (an item of a grouped tree, whatever its key looks like),
  and `initialExpandDepth`: how many levels of tree branches start open, which
  can change later without a new collection.
- `CollectionSnapshot.withChanges(from:, to:)`: a snapshot with what changed
  between two others. So a stored state that arrives late does not undo what the
  user did meanwhile.

**Items that come, go and change**

- `CollectionController.declareSections` declares several sections with one
  rebuild, also in place of the ones before (`replace: true`).
- `CollectionController.flatten`, which unpacks items that hold others whichever
  way they come in: a call, a page or a stream. It returns the items with their
  parents (`CollectionFlatItems`), so an item moves when only its parent
  changed.
- `CollectionController.rekey`: an item goes on under another key, such as a new
  one that the server gave its key. Its place, selection, open branches, edits
  and undo steps go with it. `addKeyListener` tells who else holds keys, and
  `CollectionProjection.rekeyedSlotId` and `FieldChange.withKey` help them.
- `CollectionController.overlay`: a `CollectionOverlay` changes the items that a
  page, a stream, a refresh or the application brings before they are stored, so
  that they do not take an edit off the screen that is not saved yet.
  `CollectionOverlay.removed` is called once a removal went through, and not at
  all when a callback of the app stops it, so the values laid over the items
  stay.
- `CollectionController.onReplacing`, called before a list, a page, a refresh or
  a snapshot replaces all items, so that its owner can change how they are read,
  and `afterBatch`, which calls back once no batch is in progress and the
  listeners know the rows.
- `CollectionController.replaceAll(items, keepSelection: true)`, for items that
  answer another query than the ones before: selected items missing from them
  stay selected.
- `CollectionItemInserted.entry` and `CollectionItemUpdated.replacement` are
  public: the item a change is about, also when later changes moved it.
- `CollectionProjection.hiddenItems`: the items that closed sections and tree
  branches between two positions hide.

**Selection, edits and export**

- `SelectionManager.select(key, item: ...)`: a key selected together with its
  item stays selected whatever happens to the rows, until it is unticked,
  cleared or passed to `removeKeys`, and `itemOf` gives the item back.
  `clearAll(keepGiven: true)` clears all but those.
- `CollectionEdits.setFields`, which writes several cells as one step, with the
  types `ItemField` and `FieldChange`. `CollectionEdits(write: ...)` hands the
  values of every edit, undo and redo to the application, which can save them.
  It tells with `settle` which ones were stored or given up for newer ones, and
  with `forget` which ones the server refused: a refused edit is no step.
  `settle(isOpen: true)` says that one that was given up can still be answered.
  An undo puts back what each cell showed before the edit, whatever the server
  made of that edit and whoever has changed the cell since. Edits of rows that
  are not in the list now, as after a change of the page, can be undone once
  their rows are back.
- `ItemField.areSame`, which says whether an edit from one value to the other
  changes a field.
- `ExportGrid.toMaps({bool useDisplayText = false})` and
  `ExportGrid.toJson({bool pretty = false, String indent = '  ', bool
  useDisplayText = false})`, which name missing and repeated headers apart,
  write a `DateTime` in ISO 8601, and write what JSON cannot hold as its display
  text.

### Changed

**Speed**

- Adding, inserting, removing, moving and updating items change the structure in
  place in every collection: also several items at once in groups, item trees
  and filtered trees, and items with several group values. These used to rebuild
  it and read every item. Up to 16 items that move are reported one by one,
  first those that leave, then those that come, then the sections that move;
  more are one `CollectionRebuilt`.
- A grouped tree lays out only the sections that a change touches, and items are
  added to a tree or between two others without reading the rest.
- A snapshot of a stream in another order moves the rows that are elsewhere in
  one edit. One that moved some thousands of 100,000 rows blocked the app for up
  to two seconds.
- Opening or closing everything reads the rows once: a grouped tree of 100,000
  rows opens in 10 ms, before in 64. It keeps the totals instead of adding them
  up again.
- `CollectionController.flushUpdates` applies all queued updates as one edit:
  1,000 of 100,000 sorted rows took 390 ms, now 9. When a callback throws on one of
  them, none is applied. Those ahead of it used to stay.
- The totals of groups that share items follow each edit, instead of asking for
  the key of every item again.
- `Node.findNode`, `isExpanded`, `mayHaveChildren`, `setExpanded` and
  `treeSelectionStateOf` find a node without a walk through the tree.
- Finding many rows by key after a sort, and adding thousands of items at one
  place, no longer reads the rows around them for each one.
- A search for a pattern that can begin with anything (`.{0,100}a`) takes a
  twentieth of the time.

**When something of the application throws**

- An edit changes nothing when a filter, a sort, a group value or a group sort
  throws on an item. `upsertAll` and `applyDiff` used to keep the first half,
  and a group sort that threw left the collection damaged.
- After a query or a setting that throws on an item, the next edit builds the
  structure anew. The item can be removed, and the query then holds.
- An aggregate that throws on an item throws when it is read. It used to keep
  the listeners of a `CollectionProjection` from hearing of the edit, and its
  totals stayed wrong.
- A listener that throws no longer keeps the others from hearing of a change.
  Its error goes to the zone.

**Undo**

- An edit that a listener makes of another one belongs to the same undo step,
  and so does what a callback or listener of an undo edits. An undo asked for in
  a transaction or a listener follows it. Later undos and reverts ended with
  other values.
- An undo, redo or revert of `CollectionEdits` is done when the call returns, so
  an edit made right after it can no longer fall into the middle and get lost.
  `revert` notifies the controller once, and restores the accepted rows, their
  order and their values exactly, also after more steps than the history keeps.
- A transaction of `CollectionEdits` whose callback throws during an undo, redo
  or revert is put back as it was, so it can be tried again as a whole. It used
  to stay half undone, and `revert` could then leave it so and report no
  changes. Where that fails too, it becomes two steps: the part done and the
  part undone.
- The same value entered twice in a cell is one step to undo, and no undo is
  offered that changes nothing after a value was stored late.
- When what a `revert` of `CollectionEdits` wrote is refused, the edits it took
  back are steps again. An undo and a redo that are both refused leave a step of
  several fields whole.
- Indexed `CollectionEdits`'s undo history by cell and gated idle-step eviction
  scans so refused `revert()` / `forget()` scales in O(N) (under 15 ms at 3,000
  steps, down from ~1,188 ms) while keeping simple undo semantics: each field's
  own edits stay ordered, cross-field/cross-row refused reverts restore in
  refusal arrival order (merging consecutive cells from the same multi-cell
  step), and a field already holding its accepted value during `revert()` sends
  no revert write (refusing an unsettled edit back to that accepted value does
  not restore earlier steps cleared by `revert()`).
- Preserved the unwrap chain of timed-out saves in `CollectionEdits` so a
  timed-out save stored late no longer causes `undo()` to skip the intermediate
  value.

### Fixed

**Order, groups and trees**

- `LinkManager` now indexes `LinkDirection.incoming` links consistently with
  `NodeLink.canTraverseFrom` (and uses an O(V + E) `Queue` with parent-map
  path reconstruction in BFS traversal).
- `CollectionProjection` incremental patches now look up section/tree runs via
  O(1) run indices (`_nodeRuns`/`_treeRuns`), `StructurePatcher` caches
  per-parent child order when sorting joined sections, `HighlightRules` falls
  back to lazy rebuild on large update batches or pure move pairs, and
  `CollectionPager` disposes idle child adapters on reset, replacement, or
  removed nodes.
- `Node` uses `_positions` for O(1) index/remove/replace lookups, avoids copying
  child keys in `childIndex`, and notifies only ancestors whose collapse state
  changed in `expandToThis`; `SortManager.sortSliced` starts from 16-element
  insertion runs, `bindStream(diff: true)` skips rank/LIS allocations when order
  is unchanged, `CellSearch` uses native `String.indexOf` when case folding is
  off, and `ExportGrid` streams CSV/TSV/HTML and precomputes XLSX column labels.
- `CollectionController.bindStream` with `diff: true` follows the order of each
  snapshot, also when only the order changed.
- `CollectionController.restoreState` holds what it restores of open and closed
  groups and branches until their items arrive.
- The order of groups after an item moved or named its groups in another order,
  and an outer group that stayed in its old place when its first item left it
  under a sort of the items.
- `sectionOf`, `sectionIdOf` and `sectionIndexOf`, which could name a section
  under grouping by several values. They name none there.
- `indexOfSlotId`, which did not find an item of a grouping by several values
  while no groups show.
- A group value with a `/` no longer makes the id of another group. The label of
  its header shows the value as it is.
- A page adapter of a tree no longer mixes up a node and an edge of the same
  name.
- Items stay in order when a listener of the refresh that a remote sort starts
  changes the local sort. As with filters, the items are sorted first, and then
  the server is asked.
- `SortManager.setCurrentById` sorts again after `SortOrder.none`. Values of
  different types always sort in the same order.
- `CollectionController.configure` followed a manager that had changed before the
  call only after the next edit, so the rows were sorted, filtered or grouped the
  old way until then.
- A tree accepted a cycle of parents that a filter hid. It is refused at once now.

**Selection, filters and search**

- A row that was unticked in one collection no longer comes back ticked when
  another collection of the same `SelectionManager` drops it.
- A filter with a nullable type restored unknown text as `null`, and
  `toQueryString` lost the `null` of such a filter: it is written as `$null` and
  no longer read back as an empty text, or not at all.
- `FilterCriteria.toQueryParams` and `fromQueryParams` keep every character of a
  value, and a `FilterSnapshot` keeps dates through JSON. `fromQueryParams`
  threw for a value with both a comma or percent sign and a non-ASCII letter,
  such as `Café, Inc.`.
- A text filter such as `3.0` comes back from a URL as it was written, NaN and
  infinity in a number filter no longer make `jsonEncode` of the state throw, and a
  range of dates in UTC keeps its end through JSON.
- Non-existent typed dates (such as February 31) are rejected instead of rolling
  into the next month.
- `NaN` is treated as a single distinct value in value sets and value counts.
- A `CellSearch` that reached its limit stays right as items change. It dropped
  to a single match when an update moved a match to another field.
- A `CellSearch` finds the new text of an item that was changed in place, and is no
  longer cut off at its limit once the match beyond it is gone.
- A search pattern of any depth is read without running out of stack.

**Pages**

- A later page that brings a stored item again puts its newer version in the place
  of the stored one. Of two items with one key in one page the last counts.
- When the refresh of a section fails, the next page that loads replaces its old
  items instead of joining them.

**Totals, filling and export**

- Sums and averages add up without the rounding errors of large and small values
  side by side, also in a column with an infinite value, where they were NaN.
  `first` and `last` follow a section that moves, and the highlights "above
  average" and "below average" mark nothing in a column whose values are all the
  same, and stay right after a very large number was corrected.
- `CollectionController.queueUpdates` lost what it was given after a flush in
  the same call.
- `ExportGrid` writes texts that a spreadsheet would read as a formula as text,
  also after a line break and with a full-width `=`; keeps empty rows at the end
  of a CSV file; and writes dates before 1900 as text in an XLSX file.
- `fillSeries` keeps leading zeros.

## 0.1.1

- **Snapshot `fromJson` hardening against malformed, partial, or untyped persisted payloads**:
  - `CollectionSnapshot.fromJson`: safely skips non-map component entries and accepts untyped `Map<Object?, Object?>` payloads (e.g. Hive/YAML/storage) instead of throwing `TypeError`.
  - `CollapseSnapshot.fromJson`: guards non-`List` `collapsedIds` values.
  - `GroupSnapshot.fromJson`: guards non-`List` `activeIds`, non-`Map`/untyped `orders`, and empty `activeIds`.
  - `SortSnapshot.fromJson` / `SortEntry.fromJson`: guards non-`List` `sorts`, missing/non-`String` `id`/`order`, and untyped `Map<Object?, Object?>` entries.
  - `SelectionSnapshot.fromJson`: replaces raw `.cast<String>()` / `as List<dynamic>?` with `is! List` + `whereType<String>()` and safe inverted-selection handling.
  - `FilterSnapshot.fromJson`: wraps parsed values in a defensive `List<dynamic>.unmodifiable(...)` copy so external mutations cannot mutate an `@immutable FilterSnapshot`.

## 0.1.0

- **Reactive stream & local-DB bindings (`CollectionController.bindStream`, `bindEvents`, `unbindStream`, `unbindStreams`, `CollectionStreamEvent`)**:
  - `bindStream` attaches snapshot streams (e.g. Drift `.watch()`, Firestore, repository list streams) with key-based incremental diffing (`diff: true`, custom `equals`, zero-notification no-op detection) and optional `coalesce` burst collapsing.
  - `bindEvents` attaches action/delta streams (`CollectionStreamReplace`, `Upsert`, `Remove`, `Diff`, `Clear`) with optional `coalesce` single-`batch()` flushing for 120 FPS WebSocket/repository feeds.
  - Subscriptions can be detached individually with `unbindStream(id)` or all at once with `unbindStreams()`; all bound subscriptions and coalesce timers are tracked (`activeStreamCount`) and automatically cancelled on `controller.dispose()`.
- **Layered UI ergonomics & API consolidation**:
  - `CollectionController.expandToKey` & `CollectionProjection.revealKey`, `CollectionProjection.sectionEndIndexAt`, zero-alloc `CollectionProjection.slotKindAt` (`ProjectionSlotKind`), `CollectionEdits.dirtyFieldsOf`, `SelectionManager.removeKey`, `HighlightRules.rulesToJson`, `activeFields`, `hasRowRules`, and `SortByBool`/`GroupByNum` typedefs.
  - Eliminated spurious `CollectionProjection` notifications on selection-only changes; unified terminal post-dispose `addListener` checks on `CollectionController` and `CollectionProjection`; fixed `SelectionManager.dispose()` (`_inverted` cleanup & safe `toString()`), `LinkManager.dispose()` silence, `FilterManager.clear()` single notification, `AggregationManager.configure()` / `addAll([])` / type-safe `computeOne<R>`, and `loadChildren` `extra` merging.
- **120 FPS hot-path optimizations (100k-item benchmarks)**:
  - Hoisted `RegExp`, pre-split query, ASCII fast path, and reusable `Int32List` early-exit Levenshtein in `FuzzySearchFilter`; zero-alloc ASCII matching in `SearchFilter`, `ValueTextFilter`, and `compareSortValues`; integer `civilDayNumber` math (no per-cell `DateTime.utc`).
  - Cached `Node.flattenedLength`, eliminated lazy `_keyMap` allocation in `Node.dispose()`/`clear()`/`flattenedKeys`, direct `expandAll`/`collapseAll` delegation (`group_expand_collapse_100k`: **0.004 ms**), $O(n)$ grouped sort flip (`sort_toggle_dir_grouped_100k`: **2.94 ms**), viewport frame reads (`projection_viewport_frame_100k`: **0.031 ms**), cached `CellSearch._currentIndex`, and field-indexed `HighlightRules.rulesAt` (**0.104 ms**).
  - Lazily invalidate flat `_sortedItems` during grouped single-item inserts/removals (`add_single_100k_grouped_sorted` & `remove_single_100k_grouped_sorted`: **1.10 ms → 0.015 ms**, ~70× faster).
  - Pre-allocated typed fast path in `SortManager.reverseOrder` + in-place `Node.replaceItemsUnique` (`sort_toggle_dir_100k`: **13.59 ms → 3.98 ms**, 3.4× faster).
  - Insertion-sort base runs (width 16), already-ordered merge run skipping, split asc/desc string loops, and ASCII lowercase fast path (`sort_numeric_100k`: **−22%**, `sort_text_100k`: **−25%**).
  - Direct `_sequence = ranks` assignment, `Node.adoptUnique(takeOwnership: true)`, `Node.attachFreshChild`, prebuilt `_TreeBuild` index reuse, and `_restoreExpansion` fast path (`add_all_100k`: **−39%**, `tree_build_100k`: **−34%**).
- **Cross-runtime & lifecycle hardening**:
  - Fixed `ExportGrid.toXlsx()` column width formatting for identical output across Dart VM, Chrome Web JS, and Dart2WASM.
  - Added idempotent `_disposed` guard and `close()` to `CellSearch.dispose()` and `HighlightRules.dispose()`.
  - Added `test/lifecycle_hygiene_test.dart` and `test/readme_test.dart` (verified on VM, Chrome JS, and Dart2WASM).

- Decoupled `mz_collection` (and `package:mz_collection/pagination.dart`) from `mz_foundation`: runtime dependencies are now strictly `listen: ^1.0.1` and `meta: ^1.12.0`. Unified `ChangeListenable` to implement `listen.Listenable` (`addListener`/`removeListener`, keeping `addChangeListener`/`removeChangeListener` aliases), moved `Paginator`, `PageStore`, and `PaginationState` onto `ChangeListenable`, made `PageError` and `TriggerPageError` extend `Error` directly, and replaced `CollectionEdits`'s external `UndoHistoryStore` dependency with an internal bounded undo/redo stack.
- Data features moved from mz_table (mz_table 2.0 step 4a, additive; mz_table keeps its own until the new table wires these in):
  - `ValueFilter` (`contains`, `startsWith`, `endsWith`, `blank`, `notBlank`, `values`, `range`, `compare`, `boolean`, `where`, `all`, `any`, `not`; subclasses `Value*Filter`), `ValueOperator`, `TextMatch`, `ValueTest`, JSON that also reads mz_table's saved filters and highlight conditions; `FieldFilter<T>` (a `Filter<T, ValueFilter>` over one field, saved and restored through `FilterSnapshot`); `ValueFilterParser` (`text`, `number`, `date`, `describe`, `formatValue`) from `MzFilterSpec.parse`/`describe`; `distinctValues` (counts: `FilterManager.countValues`). One date rule: a date-only operand is a calendar date and a value matches it by its calendar date (a UTC date its own day, a timed value its local day).
  - `CellSearch<T>` (find in grid; `CellSearch.collection` follows a collection's changes item by item) with a per-item text cache, `CellMatch`, `MatchRange`.
  - `HighlightRules<T, S>`, `HighlightRule<S>`, `HighlightCondition` (`value`, `withinDays`, `top`, `bottom`, `aboveAverage`, `belowAverage`); field statistics kept per change over a collection (`HighlightRules.collection`), `barFraction`, JSON that reads mz_table's.
  - `fillSeries` (from `mzFillSeries`); ISO dates a whole number of months apart continue by calendar month (and month ends stay month ends).
  - `package:mz_collection/export.dart`: `ExportGrid` / `ExportCell` with `toCsv`, `toTsv`, `toHtml` (formula escaping in all three) and `toXlsx` (dates as dates, booleans, column widths, text cut to 32,767 characters).
- `SelectionManager.selectAllExcept`, `isInverted`, `excludedKeys`, `selectedCount`; `SelectionSnapshot.allExcept` and `SelectionSnapshot.inverted` (JSON `{"inverted": true, "excluded": [...]}`, query string `excluded=`). An inverted scope's selected keys cannot be listed (`selectedKeys`, `allSelectedIn`, `countAllIn`, `count`, `allSelected` throw a `StateError`). `SelectionSnapshot.hashCode` no longer depends on key order (it already compared unordered).
- `hasMultiValueSections` is read from the grouping the structure was built with (a multi-value level below a section without values, or a seeded one, read false and lists threw a duplicate slot id). Added `CollectionController.structureGrouping`, `CollectionProjection.hasMultiValueSections`.
- An update under a `GroupOption.multi` grouping patches the structure in place; updates only a rebuild can place, or under a sorted multi-value level, still rebuild. `flushUpdates` patches until one update needs a rebuild, then rebuilds once (it used to rebuild per update).
- A rebuild orders sections that share their first item by that item's key order.
- Added `CollectionProjection.isGrouped` and `CollectionController.hasMultiValueSections`, which describe the structure as built. While a collection rebuilds in slices, slot ids, index in a section, key lookups and `sectionCandidate`/`sectionIdOf` read the structure, not the group manager's new grouping.
- New `ChangeListenable.changeVersion`, `toldVersion`, `isConfiguring` and `applyConfigured`; `CollectionController.configure` and `changesSince`; `CollectionProjection.changesSince`. A projection catches up with configured changes when it is read; a reader that follows configured changes leaves a told change to its listener (ADR-012).
- `AggregationManager.configure(add:, remove:)` changes the aggregations as configured state, telling nobody, and `AggregationManager.version` moves with every change; `CollectionProjection` works its kept aggregates out again when the version moved, as they are read (a view hands over the aggregations its settings name as it builds, ADR-011 section 5).
- `load(skipEmptyPages: true)`: while the collection is empty, an empty page is followed by the next one, yielding to the event loop between them.
- `CollectionRebuilt.cause` (`CollectionRebuildCause`) says what made a rebuild (added, removed, updated, moved, replaced, expansion, sort, filter, group, paging, restored); a batch reports one rebuild per cause. `CollectionItemInserted.isNew` tells an item that came into the collection from one that moved.
- A live `queueUpdate` feed no longer restarts a sliced rebuild forever (a search, sort or grouping at 100k rows with live updates never applied); `flushUpdates` waits for the rebuild and asks for its flush again when it ends.
- Looking up the place of a row an update just hid from the filters no longer builds its section's key index (it read every shown row of the section; 0 reads now).
- `CollectionProjection.catchUp()` applies the controller's last change at once, so a view's rows take a change before the controller's other listeners hear it (a later notify of the same change is skipped).
- `CollectionController.sectionOf` finds an item's section by its key (O(depth)) instead of scanning its siblings.
- `GroupManager.setAll` takes the given order for options of one order even when it already holds them.
- `CollectionProjection.layoutVersion`: changes only when rows are added, removed, moved, expanded, collapsed or rebuilt (not for in-place updates).

- `CollectionProjection.indexOfKey` finds an item in a tree or grouped list through the run index (about 10 scans instead of about 10,000 per newly focused row in a 100k-row tree); flat lists unchanged.

- In a sorted item tree, an update that re-sorts a root or branch among its siblings is patched instead of rebuilding the whole tree.
- Under a local sort with an unsorted group level, live updates no longer read whole sections to find a group's first rank.
- `CollectionEdits.nextStepFields` names the fields the next undo or redo step writes.
- A grouped sort finds each section's first rank once per section version instead of scanning the group on every comparison.
- CollectionProjection over an item tree: an in-place update finds its row by a binary search in its node's runs (a live-feed flush no longer grows with total rows).
- Updating or removing an item a local filter hides no longer scans its section's shown items.
- A batch whose edits insert, remove or move items, without adding or dropping a section, reports each edit's changes in order instead of one CollectionRebuilt (up to 256 moves and a quarter of the items; not for item trees).
- `CollectionController.move` patches the structure in place and shifts only the items between the two places.
- An unsorted group whose first-appearing item leaves, or which an older item joins, moves among its siblings instead of rebuilding.
- setAllExpanded (Expand all / Collapse all) also sets the remembered state of the sections a filter hides.
- `upsertAll`'s rebuild path keeps the source order.
- A group the user collapsed stays collapsed after a search or filter that hid it is cleared.
- CollectionProjection keeps section aggregates as items change (`Aggregation.accumulator`, `AggregateAccumulator`); new `totalAggregates`.
- An update that changes a sort key now moves the item past only the items between its old and new place: O(log n) comparisons plus the run of tied values, instead of O(n) per updated item.
- A load that a refresh supersedes now completes when the refresh's first page is applied or failed, not at once.
- A `queueUpdates` whose items throw midway still asks for the flush of the updates it queued, so later queued updates are not stuck.
- An item added to a section that showed only subsections and a load-more row joins the section.
- Docs: the `Aggregation.max`, `SortValue` and `PageStore` samples compile; `architecture.md`'s usage flow and notes match the API.
- List sort values compare element by element on every path.
- A sorted section moves when its first item changes its group value.
- A group keyed `'root'` (or a key with a `/`) is a section like any other; the `GroupOption` docs say a key with `/` can spell a nested section's id.
- Text filters come back from a query string as written.
- Equal filter and collapse snapshots hash alike.
- `FuzzyMatch.similarity` stays between 0 and 1 (new `FuzzyMatch.queryLength`).
- Mixed number, text and other sort values sort in one stable order instead of throwing.
- A batch (and `CVEvent.setSorts` / `setFilters`) reloads once for its remote query when it ends, and not at all when it leaves the query unchanged.
- Removing a remote filter with values reloads without it; adding one without values no longer reloads.
- `restoreState` reloads once, with the whole restored query.
- Fixed: in an item tree with an active filter, a branch the user
  collapsed stays collapsed through edits and sort changes; only a filter
  change expands the branches again.
- Fixed: `applyDiff` keeps a collapsed group collapsed when its removals
  empty it and its upserts fill it again.
- Fixed: a sort of more than 16 numbers puts -0.0 before 0.0, as
  `compare` does.
- Fixed: `GroupOption.collapsed` starts new groups collapsed (it did
  nothing); `collapsible: false` keeps them expanded.
- Docs: the `GroupOption`, sort, `Node`, page token and selection examples
  compile and say what the options do. Seeded model tests for grouped
  lists and item trees (`test/model_fuzz_test.dart`, `FUZZ_SEEDS`).
- Fixed: `SearchFilter.query` and `FuzzySearchFilter.query` replace the
  query as one change (none when it is the same): a remote search no
  longer asks the server for every item before each new query.
- Fixed: `CollectionProjection.nextItemAfter`, `prevItemBefore` and
  `adjacentItem` stop at a nullable item type's null item instead of
  skipping it.
- Fixed: a nullable item type's null item (`CollectionController<String?>`)
  is found by key like any item: `remove`, `update`, `upsert`,
  `upsertAll`, `applyDiff`, `getAll`, `sectionOf`/`sectionIdOf`/
  `sectionIndexOf`, `flushUpdates` and child pages no longer take it for
  absent (`upsert` no longer adds it twice); in an item tree its children
  stay in its branch when patched or filtered, and a parent cycle through
  it is caught. `Node.remove`/`removeByKey`/`anyItem`,
  `CollectionEdits.setField`/`remove`/undo and `GroupInfo.value` handle it
  too. Non-null item types take the same paths as before.
- Fixed: `CollectionController.sourceIndexOf` finds a nullable `T`'s null
  item.
- `FilterManager.countValues(items, valueOf, except:)` counts values over
  the items every other filter keeps (for an Excel-style value filter).
- `CollectionController` makes its sort, filter and group managers only
  from `sorts` / `filters` / `groupBy` or on first use
  (`attachSort` / `attachFilter` / `attachGroup`); `collection.sort` /
  `filter` / `group` are null until then, so code that read them on a
  controller made without options reads `controller.sortManager` (etc.)
  instead. A collection made with a `dataLoader` can take another one
  (`dataLoader` setter; adding or removing a loader throws).
- `CollectionController.queueUpdate` / `queueUpdates` / `flushUpdates` /
  `queuedUpdateCount`, `revisionOf`, and `addFlushRequestListener` /
  `removeFlushRequestListener`: live updates that merge by key (the newest
  `revisionOf` wins, so a stale update never overwrites a newer one) and
  apply in one pass when the owner flushes. Opt-in: with nothing queued it
  costs one null check. `update` / `updateAll` are unchanged.
- Performance: every sort reads each sort value once per row (plain,
  multi-level, grouped, tree, reverse and batch inserts): a 999-row sort
  read 23,562 values, now 999 (about 5x faster). `reverseOrder` now gives
  the same order as a fresh sort for case-sensitive text and -0.0, and a
  subclass overriding `compare` on a value, comparable or custom sort
  option is ignored at every size (it was ignored from 1,000 rows).
- `CollectionController.setAllExpanded`: expands or collapses every group
  and branch in one walk of the tree, reporting the same changes as a
  `batch` of `setExpanded` calls (which looked each section up again).
- `CollectionController.addRemoteRefreshListener` and
  `removeRemoteRefreshListener` (a `RemoteRefreshListener` gets the
  refresh that a change to the remote filters or sorts starts), so an
  owner can log it, report its failure and keep state such as a highlight
  in step (the failure is still left in `pagination` and never escapes
  uncaught). Several owners can listen at once, like `addChangeListener`
  (it replaces the single settable `onRemoteRefresh` of an earlier
  unreleased change).
- `SelectionManager.lastChange` (a `SelectionChange`): the keys the change
  that made the current `version` selected and deselected in one scope, or
  null when it is not described key by key, so a mirror of the selection
  follows it in O(changed).
- **Breaking**: legacy-only modes removed (ADR-007 step 6; collection_view
  2.0 uses none of them):
  - `CollectionProjection`'s `mask`, `sectionCollapse`, `childSections`,
    `subtree` and `rootItems` options, `VisibilityMask` and
    `VisibilityEvaluation`. Collapse
    through `projection.collapse` / `expand` / `toggleCollapse` (or the
    node's own collapse state). `GroupInfo.collapsed` and
    `GroupInfo.valueOf` are gone; `GroupInfo.isCollapsed` reads the node
    and `GroupInfo.value` the group option's `valueBuilder`.
  - `CollectionController.place`, `placementOf`, `placedKeys`,
    `clearPlacements` and `groupValueAt`. An item's section follows its
    group values; move an item by updating it. `declareSection` and
    `insertInSection` stay.
  - `EqualityKeys`: pass a `keyOf` that derives a key from the item.
  - `GroupSelection`, `GroupSelectionHost`, `GroupSelectionState`,
    `GroupSelectionChange`, `GroupCollapse`, `GroupCollapseHost`,
    `SectionSelection` and `SectionCollapse` (the rules for caller-owned
    group flags).
  - The deprecated `SlotManager`, `Slot`, `ItemSlot` and
    `GroupHeaderSlot`: use `CollectionProjection` (`headerAt`, `getItem`,
    `isHeader`).
  - `Node.keyEditsSince` and `Node.keysVersion`.
- **Breaking**: one `PageResponse` type. The collection controller's
  `PageResponse` subclass is gone; `package:mz_collection/pagination.dart`'s
  `PageResponse` now carries `consumedCount` and `application`, and
  `PageApplication` moved there too. `mz_collection.dart` re-exports both,
  so it and `pagination.dart` can be imported or exported together
  without an `ambiguous_export`. Constructor calls are unchanged;
  `PageResponse.empty()` keeps `consumedCount: 0`. Code that cast an
  engine response to the collection's `PageResponse` drops the cast.
- `CollectionController.batch(edits)`: the mutations inside notify once,
  after `edits` returns (nested batches: after the outermost), and a
  `CollectionProjection` updates its positions once. The structure still
  changes edit by edit; only notifications wait (selection and paging
  ones too). The notification reports one mutation's changes as they
  were, in-place updates only as `CollectionItemUpdated`s (each position
  once), anything else as one `CollectionRebuilt`. An error inside still
  notifies the changes made before it, then propagates; nothing is
  notified when nothing changed or the controller was disposed inside.
  Returns what `edits` returns. `isBatching` and `hasPendingChanges`
  report it; a `CollectionProjection` defers collapse and
  `rebuild()` writes made during a batch to the batch's notification.
  `CollectionEdits.transaction`, `undo` and `redo` run in a batch: one
  notification per step. Benchmark: `dart run benchmark/batch.dart`
  (1000 mixed adds/updates/removes at 100k flat items with a projection
  and a reading listener: 30.3 s unbatched, 0.33 s batched).
- Faster: `CollectionEdits.remove` finds the row's source position with
  `sourceIndexOf` (O(log n)) instead of scanning the source (about 1.1 ms
  less per removal at 100k; `dart run benchmark/keyed_row_edits.dart`).

- `CollectionProjection.rootItems` (default true): false gives the items
  the controller's root holds itself (no grouping level placed them in a
  section) no positions; edits to them change nothing. Item trees ignore
  it.
- `CollectionProjection.headerIdAt(index)`: the section id of a header
  slot (null otherwise), without the counts `headerAt` computes.
- `CollectionProjection` takes opt-in sources (all default to null; with
  none set it behaves as before; item trees ignore them):
  - `mask`: a `VisibilityMask` whose hidden keys get no slot. A section
    whose items are all hidden keeps its header. Hiding or showing a few
    keys, and single adds, removes and updates in a masked section, are
    patched in place; many keys at once (over 64) reset.
  - `sectionCollapse`: a `SectionCollapse` that decides which sections
    are collapsed instead of the nodes' own flags (a section it says may
    not collapse never hides its rows). `expand`/`collapse`/`toggle`
    and the `*All` methods write to it; `CollectionExpansionChanged` is
    then ignored. A flag change patches the section in place.
  - `childSections`: the order a section's child sections are shown in
    (a caller's order, e.g. collection_view's legacy group order). A
    `CollectionSectionMoved` then rebuilds.
  - `subtree`: a section id; only that section and its descendants are
    projected.
  A mask or collapse change written while the controller is notifying is
  applied after the projection has followed that notification;
  `rebuild()` called then is deferred the same way.
- `CollectionProjection.itemSlotCount`, `itemOrdinalAt(slot)` (O(1)) and
  `slotOfItemOrdinal(ordinal)` (O(log runs)): item rows numbered without
  headers.
- `CollectionProjection`: finding the run of a slot no longer keeps a
  per-slot `Int32List` (copied on every add and remove, O(n)); it checks
  the last and next runs, then binary-searches run starts. A single add
  or remove at 100k rows drops from about 400µs to about 40µs.
- `GroupInfo.collapsed`: the collapse state the projection used (from
  its `sectionCollapse` when set); `isCollapsed` reads it.
- `CollectionItemRemoved.key`: the removed item's key.
- `CollectionController.changeSerial`: incremented before each
  notification's listeners run.
- `VisibilityMask` is a `ChangeListenable` (notifies on each change) and
  adds `visibleLengthBefore(node, index)` (O(log h)). Its change log now
  rolls (drops the oldest versions instead of the whole log when full).
  Per-node hidden positions follow `Node.keysVersion` and replay the
  node's key edits (single inserts and removes shift them) instead of
  re-reading the node; an update counts only the node's own changed keys.
- `Node.keysVersion` (changes when keys are inserted, removed or moved,
  not when an item is replaced under the same key) and
  `Node.keyEditsSince(version)` (the single inserts and removes since
  then, or null).
- `SectionCollapse` is a `ChangeListenable` with `changedSections` and
  `batch(body)` (one notification for nested changes); `collapse` and
  `collapseAll` notify once.

- `CollectionController.insertInSection(nodeId, index, item)`: adds a
  new item at a position inside its section (just before the item shown
  there, in source order too), patched in place like `add` instead of the
  rebuild `insert` makes. The item takes a source rank between its
  neighbours'; when they are consecutive, the shorter run of consecutive
  ranks beside it moves by one (`sourceRankOf` values keep their order
  but may shift). Needs a collection without a local sort, outside item
  trees. collection_view's caller-built legacy groups insert and move
  their members with it.

- `CollectionController`: an append (`addAll`, `upsertAll`, `applyDiff`)
  or prepend (`prependAll`) patched into existing sections now reports
  one `CollectionItemInserted` per item (in display order, each index
  counting the rows inserted before it), followed by the
  `CollectionSectionMoved` of a section whose first item it became,
  instead of `CollectionRebuilt`. It still reports a rebuild when it
  creates a section, adds more than 16 items, comes with other changes in
  the same notification, or moves sections whose first items changed
  together. `CollectionProjection` patches its rows from these.
- `CollectionController.sectionIndexOf(key)`: an item's position among
  its section's own items in O(log n) comparisons (binary search by the
  section order), without reading the section again after each change as
  `Node.indexOfKey` does. Single removals find the item in its section the
  same way instead of scanning it.
- `VisibilityMask.visibleIndexOfPosition(node, index)`: `visibleIndexOf`
  for a caller that knows the item's position in the node.
  collection_view's legacy store uses both for the index a removed item
  keeps (O(log n) instead of an O(n) read of the section).

- `SectionCollapse`: collapse state of a section tree (`Node`s) with the
  `GroupCollapse` rules unchanged (a section that may not collapse or
  already has the value does not change; `cascade` sets the leaves first;
  a section seen for the first time takes its parent's flag). Flags are
  kept by section id, so they outlive the nodes across rebuilds; reads
  and writes by id are O(1). `collapseAll` resolves against the root's
  flag (the "everything collapsed" flag) and sets every section.
  collection_view's legacy store keeps its groups' collapsed flags in it.

- `SectionSelection`: selection of a section tree (`Node`s) with the
  `GroupSelection` rules unchanged (sticky section flags by node id,
  hidden items selected with their section, parents that follow, a
  section seen for the first time taking its parent's flag, so a selected
  root selects new sections). Item flags live in a `SelectionManager`,
  hidden keys in a `VisibilityMask`; `selectedCount` is O(1) and
  `visibleSelectedCount` / `hasVisibleSelected` O(1) amortized (patched
  per changed key; read again only after a change made behind its back or
  one the mask's log no longer holds). `expect` / `arrive` give items
  added through another component the selection they asked for when they
  land in their section. collection_view's legacy store keeps its items'
  and groups' selection flags in it.
- `SelectionManager.version` (bumped once per change, also by
  `removeKeys(notify: false)`) and `selectedKeys()` (a live view of a
  scope's keys, without the copy `allSelectedIn` makes).
- `VisibilityMask.keysChangedSince(version)`: the keys shown or hidden
  since a version, from the change log (null when the log no longer
  reaches back).

- Keyed lookups for views that read per row: `Node.indexOfKey(key)`
  (an item's position in its node, O(1) from a position map built once
  per node `version`), `CollectionController.sectionIdOf(key)` (the id of
  the section holding an item, kept per key and checked on read, so O(1)
  amortized instead of `sectionOf`'s path walk and scan),
  `CollectionController.sourceRankOf(key)` (the source-order rank that
  breaks ties in sorted sections) and `sourceIndexOf(key)` (the position in
  `sourceItems`, a binary search by rank). `VisibilityMask` now reads
  positions through `Node.indexOfKey` instead of its own key map.
  collection_view's legacy `CVItem.index` and `CVItem.group` are now
  computed from them.

- `VisibilityMask`: hidden keys for views whose filtered-out items stay
  in place (their section, position and selection) and are only hidden,
  with a `version` bumped once per change. `visibleLengthOf`, `visibleAt`,
  `visibleIndexOf`, `nodeIndexOfVisible` and `visibleItemsOf` read a
  `Node`'s own items through the mask, cached per node until the node or
  the mask changes; a change to a few keys patches the cache from a short
  change log (`changeLogCapacity`) instead of reading the node again.
  `evaluate` tests a predicate over many items in `SlicedWork` slices and
  changes the mask in one step at the end (`replace: true` makes the
  result the whole mask; `cancel` discards it); `apply` does it at once.
  collection_view's legacy filter pass now runs on it.

- `CollectionItemUpdated` (a new `CollectionChange`) and
  `ProjectionUpdate` (a new `ProjectionChange`): updating an item that
  still sorts at the same place in the same section (`update`, `upsert`,
  `upsertAll`, `applyDiff` with updates only, and item-tree leaves) now
  replaces it where it is and reports "this row changed", instead of a
  removal plus an insertion (or a rebuild, for `upsertAll` with only
  updates). The projection keeps its position index and key lookups.
  Finding an item by key (`update`, `remove`, `upsert`) is now a binary
  search by source order instead of a scan, and finding it in its section
  a binary search when it is still in sort order. Exhaustive switches over
  `CollectionChange` and `ProjectionChange` need the new cases.

- With a local sort, adding, prepending or updating fewer items than a
  32nd of the collection merges them into the kept sorted list by binary
  search and block copies instead of comparing and copying every item one
  by one (`benchmark/mutations.dart`, AOT, 100k items: `page_add_100`
  16-17 → 12-13 ms; collection_view's legacy store, 20k items with a
  value sort, VM: a single add, store included, 3.6 → 1 ms).
- Sections that tie under their level's group sort are ordered by their
  first items as the collection shows them (its local sort, then source
  order), the same in a rebuild and in-place patches. Patches used to leave
  a tied section where it was when its first item changed (removed,
  prepended before, moved or added before it, re-sorted, or a sort
  change), so a rebuild could order the sections differently; they now
  move it among its ties in place. A rebuild with more than 32 tied
  sections no longer scrambles them (`List.sort` is not stable). See
  `GroupOption.sortOption` and `benchmark/sorted_sections.dart`.
- `CollectionSectionMoved` (a new `CollectionChange`): a single add,
  remove, update or placement that moves a tied section reports the item
  change and then the section's move (deepest section first), not a
  rebuild. `CollectionProjection` moves the section's rows in place
  (`ProjectionRemove` and `ProjectionInsert`; a collapsed section moves
  its header row only). Exhaustive switches over `CollectionChange` need
  the new case. A moving section's place is found by binary search (after
  a check of its neighbours), also when a prepend, update or removal of
  several items changes one section's first item per level, and
  `Node.reorderChild` re-adds only the children from the new place on
  instead of rebuilding the child map.
- `CollectionController` creates a new section of a sorted group level in
  place (binary search among its siblings) when an append, insert, replace,
  update or placement opens it, instead of rebuilding every section, also
  when it ties a sibling or a sibling has subsections (a new tied section
  at 100k items: 80-130 ms rebuild, now 0.02-2.5 ms, AOT). It still
  rebuilds when the level has declared sections.
- Without a local sort, checking whether a patch keeps an unsorted
  group's first appearance reads each section's first item instead of
  scanning its items (`benchmark/placements.dart`, AOT: 200 removes
  155-204 → 61-93 ms, 199 placements 502-560 → 280-341 ms).
- Declared sections and per-key placements on `CollectionController`:
  `declareSection` / `undeclareSection` / `clearDeclaredSections` /
  `declaredSections` keep a section while it holds no items (after its
  siblings, in declaration order); `place` / `placementOf` / `placedKeys`
  / `clearPlacements` group chosen items as if their group values were the
  given ones. `groupValueAt` reads an item's group value per level,
  placements included, and `GroupInfo.value` (new optional `valueOf`) uses
  it. `GroupOption.groupKeyForValue` turns a group value into its key.
  Single placements patch in place; see `benchmark/placements.dart`. Used by
  collection_view's legacy store and caller-built groups.
- `GroupSelection` / `GroupSelectionHost` and `GroupCollapse` /
  `GroupCollapseHost` (`src/selection/group_selection.dart`): selection
  and collapse rules for groups whose flags the caller keeps. Sticky group
  selection (a selected group stays selected while members join it, and
  members admitted without a choice of their own arrive selected), parents
  that follow their members, hidden members that never decide a group's
  flag, and a collapse that can cascade to the leaves. Each group keeps a
  cursor, so selecting every member of a group is O(n) instead of O(n²).
  Used by collection_view's legacy `FlatGroup` / `MultiGroup`.
- `SortOption.none`'s comparator takes `Object?` arguments instead of
  `Never?` (the analyzer's `prefer_void_to_null`); it still returns 0.
- `SlicedWork`: work done in steps, in slices of at most `budget` with
  a yield between them (`run`) or all at once (`finish`); `onDone` runs
  once and `done` completes. Used by collection_view's legacy store for
  its sliced filter pass and section fill.
- `compareSortValues`, `compareSortValueLists` and
  `compareWithComparators`: the comparison rules of the value,
  comparable / custom and comparator sort options as public functions,
  which those options now use. Strings are tested before other
  `Comparable`s (same result, cheaper on the web). Used by
  collection_view's legacy sort options.
- `SortOption.caseSensitive` (value, comparable and custom options):
  strings compare with their letter case when true; the default still
  ignores case. `copyWith` keeps it, and `SortManager`'s fast paths
  honour it.
- Sort options typed on a nullable item type pass null items to their
  getters and comparators instead of treating them as missing values
  (a comparator option no longer calls every pair with a null item
  equal). Non-nullable item types behave as before.
- `SearchFilter.matchesItem(item, valuesRetriever, query)` applies the
  search rule to one item without a `SearchFilter`; a null or empty query
  matches without reading the values. Used by collection_view's legacy
  `LocalSearch`.
- `Filter.addAll` and `Filter.removeAll` change several values as one
  change, and `Filter.replaceAll` replaces the values like `setAll` but
  does nothing (no notification) when they are already the same set; each
  returns whether the values changed. `Filter.valuesView` is a live,
  read-only view of the values in the order they were added (`values`
  stays a copy). Used by collection_view's legacy `CVFilter`.
- Pagination engine (`package:mz_collection/pagination.dart`): additions
  for paginators whose pages live in caller-owned storage, used by
  collection_view's legacy `Paginator`. `Paginator(singleFlight: true)`
  (also on the factories, `InfinitePaginator` and `ManualPaginator`) loads
  one page at a time across every key: `onStart` while a request is in
  flight is ignored and returns `null`, and any key's completion, error or
  invalidation ends it. `reset(reopen: [edge])` leaves those edges
  reporting more pages, so `isEnabled` admits the new run's first page
  (a subclass that overrides `reset` adds the parameter and passes it on,
  as the example's paginators now do).
  The protected `clearStore()` hook empties storage on `reset` (override it
  with `applyResponse`; the default clears the `PageStore`).
  `invalidate(request, isDirty: false)` clears without notifying.
- Scheduling (`package:mz_collection/scheduling.dart`, pure Dart, no
  collection code): `Schedule` over dated `ScheduleTask`s and their
  `ScheduleLink`s (finish-to-start, start-to-start, finish-to-finish,
  start-to-finish, with a lag in days). `conflicts()` lists the links the
  dates break, `resolve()` moves waiting tasks later so every link holds
  (keeping their length; `pinned` tasks stay), `criticalPath()` and
  `slack()` find what sets the plan's end, `cycles()` finds circular
  links, and `rollUp()` gives parents the span of their children.
- The snapshot `fromQueryString` factories threw an `ArgumentError` for a
  query whose parameter name or value held raw (not percent-encoded)
  non-ASCII text, such as `selected=é`. Such parts are now skipped like
  other malformed parts, as `PaginationSnapshot.fromQueryString` already
  did.
- `PageRequest.fromQueryParams` threw a `FormatException` for a `sort` or
  `group` part with more than one `:`, so a request whose sort or group id
  contains `:` did not survive `toQueryParams`, and a crafted URL crashed
  the parser. `SortCriteria.fromQueryParams` and
  `GroupCriteria.listFromQueryParams` now read the direction or depth after
  the last `:` and skip empty parts instead of throwing. Ids and filter
  values that contain `,` are still not escaped in `PageRequest` query
  params.
- After a failed refresh, a leading-edge load prepended its page to the
  previous query's rows, and when both edges then loaded, the second
  first page to land replaced the first one's rows while that edge's token
  kept counting them. The top-level rows are now stale as a whole: the
  first edge page to land replaces them and the others extend it.
  `restoreState` that resets one loaded edge (an exhausted one) resets the
  other edges too, for the same reason.
- `GroupSnapshot` captures the direction of each group option's
  `sortOption` (new `sortOrders`, optional `fromData(sortOrders:)`,
  `sortOrders` in JSON and `groupSort=id:desc` in the query string) and
  `GroupManager.restoreState` applies it. Snapshots without it parse as
  before and leave the current direction alone; malformed entries are
  ignored.
- Snapshot query strings round-trip ids, keys and values containing `,`,
  `:` or `%` (selection, sort, filter, group and collapse): the
  parameters were decoded before being split, so `a,b` came back as two
  ids and `100%` threw. Malformed parts are now skipped instead of
  throwing.
- `findBestSubstringMatch` and `findAllSubstringMatches` apply the same
  short-query cap as `FuzzySearchFilter` (a query of n code points
  tolerates at most n ~/ 2 edits), match on code points so their offsets
  never split an emoji's surrogate pair, and report offsets into the
  original text even when lowercasing changes its length (e.g. `İ`).
- Folded the `mz_pagination` package in as the library
  `package:mz_collection/pagination.dart` (Pankaj, 2026-10-08):
  mz_collection was its only consumer. It exports exactly what
  `package:mz_pagination/mz_pagination.dart` exported and still depends on
  nothing but `mz_foundation` and `meta` (checked by
  `tool/workspace.py check`). `mz_collection.dart` re-exports the same
  token, edge and state types as before. Its tests, benchmarks, gallery
  (now the example's Pagination section, whose shell gained right-to-left
  and text-size switches), CLI example and skill
  (`mz-collection-pagination-requests`) moved here. Its history before the
  fold:

  #### mz_pagination 0.0.1 (unreleased, never published)

  - Fixed defects found by the example gallery:
    - `hasMore` is tracked per edge: the new `hasMoreFor(edge)` reports one
      edge, `hasMore` reports whether any edge has more, and `isEnabled`
      checks the request's own edge, so an ended leading page no longer
      closes the trailing edge.
    - `isFirstOffset` / `isLastOffset` follow the end of the loaded range
      (trailing `OffsetToken` plus items received, also when `applyResponse`
      bypasses the store) instead of staying at the construction value.
    - `error()` / `hasError()` with the default null key return the most
      recently recorded error of any key, as documented.
    - `invalidate` notifies listeners when it clears state and is ignored
      after disposal.
    - `hasMore` is `false` until the first successful response and again
      after `reset()` (it was `true` after reset).
    - `isLoading` is true while any key is in flight: `cancel(key:)`,
      `onComplete` and `onError` for one edge no longer clear it while another
      edge is loading.
    - `PaginationState.restoreState` is ignored after `close()`.
    - `PaginationSnapshot.hashCode` no longer depends on key order, so equal
      snapshots hash equally.
    - `PaginationSnapshot.fromQueryString` skips parameters with malformed
      URL encoding instead of throwing.
  - Added `Paginator.invalidateGeneration(request, generation)`: like
    `invalidate`, but only while that `onStart` generation is still the latest
    for the request's key, so a caller handling its own failure (for example
    with `ignoreError`) no longer clears a newer request's loading flag.
  - Documented that `PaginationState.complete` also applies after `reset`,
    `resetAll` or a repeated `register` (the id need not be loading).
  - `PaginationSnapshot.fromJson` no longer throws when `offsets` is not a
    map or is a map without `String` type arguments; like `fromQueryString`
    it skips malformed entries.
  - Documented that `PaginationState.register` / `registerAll` replace an
    existing id's state (keeping its hint), that `reset`, `resetAll` and
    `restoreState` do not return to the `register(initialToken:)` token, that
    `reset` keeps hints by default while `resetAll` clears them, and that
    `hintedIds` includes ids whose hint is `false`.
  - Example: interactive Flutter gallery in `example/gallery/` (one page per
    feature, fake server with latency/error/empty toggles, live log, light/dark,
    right-to-left and 1x-2x text size; inventory in `example/FEATURES.md`).
    The package and the `bin/` CLI example stay pure Dart.
  - Renamed the retry callback type `AsyncCallback` to `PageRetryCallback`
    (it clashed with Flutter's `AsyncCallback`).
  - Sources grouped in feature folders under `lib/src/` (`model/` and `paginator/`); the
    public library is unchanged.
  First package release, extracted from the original CollectionView
  `mz_paginator` (see `SOURCE.md`). Pure Dart: no Flutter, network or
  collection-engine dependency; items stay direct `T` values.

  - `Paginator` with `Paginator.manual` (`ManualPaginator`) and
    `Paginator.infinite` (`InfinitePaginator`): flat leading/trailing edge
    pagination driven by `onStart` / `onComplete` / `onError`, with
    generation tokens that drop stale completions after `reset` or `cancel`.
  - `PageStore`: a listenable store of accumulated items with an unmodifiable
    `items` view; `addResponse(prepend: true)` for leading-edge pages.
  - `PaginationState`, `EdgeState`, `LoadingStatus` and `PaginationSnapshot`:
    per-trigger loading, error, token and hint state for trigger-scoped
    pagination, optionally caller-owned (`triggers:`, `reset(triggerIds:)`).
  - Requests and responses: `PaginationRequest`, `BasicPaginationRequest`,
    `PaginationEdge`, `PageResponse` and the `PageToken` family
    (`EmptyToken`, `EndToken`, `OffsetToken`, `CursorToken`).
  - Errors: `PageError` and `TriggerPageError` with retry callbacks.
  - Disposal releases owned stores, trigger state and error/generation maps;
    `onStart` / `onComplete` / `onError` / `reset` / `cancel` and store writes
    after disposal are ignored (`onStart` returns null).
  - Bundle the `mz-pagination-requests` consumer skill.

- Paging and refresh races found by a model-based fuzz test
  (`paging_race_fuzz_test.dart`):
  - A refresh started by a remote filter, search or sort change that fails
    no longer escapes as an uncaught async error; the error is in
    `pagination` (`hasError`) as for any failed load.
  - After a failed `refresh` (or `refreshChildren`), the next `load` (or
    `loadChildren`) replaces the stale rows with its first page; it
    appended the first page to them, mixing two queries' rows (for
    `loadChildren`, in item trees; a group section's first page continues
    after the rows the top-level page gave it). The same holds for an edge
    or tree node that `restoreState` resets to its first page (a
    `PaginationSnapshot` keeps offsets only, so an exhausted edge
    restarts).
  - Children loaded while a `refresh` is in flight are no longer lost
    when its first page replaces every row: the nodes' paging restarts (a
    later child page still in flight is retired), so `loadChildren` loads
    them again instead of continuing past them.
  - A child page that lands after its node left the collection is
    dropped (it left invisible orphan rows) and the node's paging restarts.
  - `refreshChildren` replaces the node's stored descendants, including
    those hidden by a local filter (they stayed), and puts the children in
    the new page's order (rows still there kept their old order).
- `CollectionProjection.collapse`, `expand`, `toggleCollapse`,
  `collapseAll`, `expandAll`, `collapseWhere`, `expandWhere` and
  `collapseToLevel` (and `SlotManager`'s) go through the controller, so
  other projections of the same controller and its listeners follow. They
  changed the shared sections silently: another projection kept showing
  the old expansion and then missed items added to a section collapsed
  this way, even after it was expanded again.
- `CollectionProjection.aggregatesAt` (and `SlotManager` header
  aggregates) count an item once when a multi-value group option below
  the section shows it in several subsections: a department's salary sum
  grew when tags were grouped below it (gallery projection page).
  `GroupInfo.totalCount` still counts references, and
  `CollectionController.items` / `length` document that they list such
  an item once per section.
- `GroupInfo.label` and `GroupHeaderSlot.label` keep a group key that
  contains `/` whole (a month key `2024/01` showed as `01`, a department
  `R&D/QA` as `QA`): the label is the id without its parent section's id.
  `GroupOption` documents that a top-level key `root` or keys containing
  `/` make section ids ambiguous.
- A custom `FilterManager.setExpression` expression applies while no
  filter has values: `hasActiveLocalFilters` (which `filter` and the
  controller check) was false then, so `FilterNever`, `~filter.ref` of an
  empty filter or a custom `FilterExpression` let every item through
  while `apply` rejected them (gallery filtering page: the `~department`
  and `FilterNever` presets showed all rows). `setExpression` documents
  that filters the expression does not name are ignored and how empty
  filters combine.
- Documented that `Node.addChild` (and `addChildren`, `insertChildAt`,
  `children:`) leaves a node attached elsewhere in its previous parent's
  children, and that a `GroupSnapshot` does not capture the direction of
  a group option's `sortOption`.
- `CollectionEdits.undo`, `redo` and `revert` called while another is in
  flight run after it instead of failing with a `StateError`; an edit made
  meanwhile (which threw after changing the collection, leaving the change
  out of the history) is recorded when the operation in flight ends.
- `FuzzySearchFilter` no longer matches everything for a query no longer
  than `maxDistance`: a query (or query word, for the word strategies) of
  n characters now tolerates at most `n ~/ 2` edits, capped by
  `maxDistance`. With the default of 2, a one-character query must match
  exactly and a two- or three-character one allows one edit (it allowed
  two, so `zz` matched every value). Behaviour change: short queries
  match fewer values; queries of four or more characters are unchanged.
- `levenshteinDistance`, `damerauLevenshteinDistance`, `similarity`,
  `FuzzyMatch.similarity`, `SubstringMatch.similarity` and
  `FuzzySearchFilter` count Unicode code points instead of UTF-16 code
  units, so an emoji is one character (one edit, not two).
- `SortManager.captureState` keeps sorts in the chain whose order is
  `SortOrder.none` (written as an empty order code, `id:`), so
  `restoreState(captureState())` no longer drops them from the chain; a
  later order change on such a sort did nothing. A snapshot's empty order
  code now parses as `SortOrder.none` (a missing one is still ascending).
- Fixes found by the example gallery: a tri-state sort cycle returns to
  source order (it reversed instead of sorting); `Filter.toggle` honours
  `singleSelect`; deselecting in an unused selection scope leaves no empty
  scope; undoing a row removal restores the row's field edits as dirty;
  a local filter change no longer refreshes from the server when a remote
  filter is registered (only remote filter value changes do);
  `LinkDirection.incoming` links are followed from their target.
- A sort set to `SortOrder.none` keeps source order on lists of 1,000 or
  more items (`SortManager.sort` and `sortSliced` read it as descending).
- `CollectionProjection.collapseToLevel(level)` counts levels by section
  depth (0 = top-level sections), as documented; it counted the root, so
  `collapseToLevel(1)` collapsed the top-level sections too.
- `SortManager.setCurrent` on the current primary sort notifies (and calls
  `onSortChanged`) once instead of twice, so a remote sort toggle sends one
  request. The controller refreshes when the remote sorts change, including
  when the last one is cleared or removed, and no longer when only a local
  sort changes.
- A `CollectionSnapshot` of a controller without filter values clears the
  filters it is restored into: `toJson` keeps the empty filter map, and
  `fromQueryString('')` parses every component (empty) instead of
  returning `CollectionSnapshot.empty()`, so an empty query string resets
  sort, selection and the rest like any other query string.
- Removing a bidirectional link no longer leaves its nodes in
  `LinkManager.linkedNodes`, `sourceNodes` and `targetNodes`.
- `Node.depth` is right for every node of a subtree added with
  `addChild`, `addChildren`, `insertChildAt` or the `children:`
  constructor argument, and of one removed with `removeChild`,
  `removeChildren` or `clearChildren` (only the subtree's top node was
  updated).
- An item tree rejects a parent cycle: a change that makes an item its own
  ancestor (`update` moving it under a descendant, or bulk data with a
  cycle) throws an `ArgumentError` named `parentKeyOf` and leaves the
  collection unchanged; the cycle's rows used to disappear silently.
- `SortManager.current`, `currentOrder`, `setSortOrder` and `toggleOrder`
  document what they do with no active sort: `current` falls back to the
  first registered option (null only without options), and the order
  methods change that option without adding it to the chain or notifying.
- `CollectionController.restoreState` drops restored selected keys whose
  items are not in the collection (as removing an item does), unless the
  collection is empty or has a `dataLoader`, where they may load later.
- Documented that a `PageRequest` lists every active filter, search term
  and sort, local ones included (unchanged behaviour), on `PageRequest`,
  the `dataLoader` parameter, the README and the gallery's remote page.
- Flipping the direction of a `ComparatorSortOption` with a secondary
  comparator keeps the secondary order: the controller reversed its cached
  order, which also reversed the secondary ties. New
  `SortManager.canReverseOrder` tells when `reverseOrder` applies.
- `CustomSortOption.setCurrentIndex` does nothing on an option without
  values (it threw an `ArgumentError` from `clamp`) and throws a
  `StateError` after `close`, like the `current` setter.
- `refresh` resets the pagination of every edge, group and tree node (it
  reset only the refreshed edge) and retires their requests in flight, and
  `refreshChildren` does the same for the nodes below the refreshed one.
  Loaded children are dropped by the reload, so a later `loadChildren`
  continued from their old token and skipped the first pages for good
  (lazy-tree page: expand a folder, then "refresh roots").
- `refreshChildren` passes its `extra` to the loader (it was ignored);
  `loadChildren` documents that `extra` replaces the default
  `{'nodeId': nodeId}`.
- `CollectionSnapshot.empty` and `restoreState` document that null
  components are left as they are, so restoring `empty()` changes
  nothing; restore `fromQueryString('')` to reset.
- `Node.addChild`, `addChildren`, `insertChildAt` and the `children:`
  argument throw an `ArgumentError` when the child is the node itself or
  one of its ancestors (it overflowed the stack); `addChildren` checks
  every child before adding any.
- Renamed `Listenable` to `ChangeListenable` and `Listener` to
  `ChangeListener`, and removed the `ValueChanged` typedef
  (`SortManager.onSortChanged` takes a plain function type), so the names
  no longer clash with Flutter's when both are imported.
- `FilterManager.defaultMode` is now `FilterManager.mode`.
- Sources grouped in feature folders under `lib/src/`; the public library
  is unchanged.

### Added

- `CollectionController.isRebuilding`, `whenSettled()` and `settle()`:
  await a sliced rebuild ([sliceThreshold]) or finish it synchronously
  before an edit that needs the final structure.

### Changed

- A sort change on a grouped collection re-sorts each section's items in
  place instead of grouping again: no group values are recomputed and the
  sections (and their expansion) are the same objects afterwards.

### Fixed

- `FilterManager.restoreState` (and `CollectionController.restoreState`)
  threw a `TypeError` for every typed filter (`Filter<T, String>`, ...)
  restored from `FilterSnapshot.fromJson` / `fromQueryString`, whose values
  are untyped. Values are now converted to the filter's type: numbers and
  booleans parsed from a query string become text for a `String` filter,
  integers become doubles for a `double` filter; values that do not fit are
  skipped.
- `removeWhere` with a predicate that edits the collection threw a
  `ConcurrentModificationError`; it now throws the documented `StateError`
  ('Collection changed during predicate') like `update` does.
- `whenSettled()` never completed when a sliced rebuild was replaced by a
  synchronous one (for example a sort change after removals brought the
  collection below `sliceThreshold`); it now completes then. A sliced
  rebuild that throws (a sort key or filter predicate) completes pending
  `whenSettled()` futures with the error instead of leaving `isRebuilding`
  true forever; `settle()` rethrows such an error after failing them too.
  `whenSettled()` callers keep waiting when a listener of the finished
  rebuild starts another one.
- `CollectionProjection` over a disposed `CollectionController` reads as
  empty (`totalSlots` 0, null items) and releases its indexes, instead of
  reporting stale positions and throwing `RangeError` from `getItem`,
  `indexOfKey` and `slotIds`.
- `CollectionEdits.dispose` is terminal and drops dirty state (it kept
  removed items alive). Afterwards `setField`, `add`, `remove`, `record`,
  `transaction`, `undo`, `redo` and `revert` throw a `StateError` before
  touching the controller; `setField`, `add` and `remove` used to change
  the controller and then throw from the disposed history.
- `dispose` also drops the sorted copy and other derived item lists, so a
  disposed controller no longer keeps domain objects alive (Chrome heap
  soak, `--heap-workload domain-collections`: one retained entity before,
  none now; it was there before the in-place edits too).
- A multi-value grouping that returns the same value twice places the
  item in that group once.
- An `update` that moves an item out of the only content of a group on
  its new path rebuilds instead of failing.

### Performance

- Item trees (without an active filter) patch single `add`, `remove` and
  `update` in place, including moves to another parent with the subtree:
  41–42 → 5–7 ms per edit at 100k items (VM, `benchmark/tree.dart`). Leaf
  edits among existing siblings reach `CollectionProjection` as splices
  (`ProjectionInsert` / `ProjectionRemove`): adding a leaf to a fully
  expanded 100k tree takes 0.24 ms, re-sorting one 0.44 ms.

- `addAll` merges new items into their sections in place (new unsorted
  groups go last), and `removeAll` / `removeWhere` drop items by
  binary-searched index in one pass: a page of 100 at 100k items (VM)
  adds in 2 ms instead of 21–25 and leaves in 5–8 ms instead of 19–28;
  `upsertAll` and `applyDiff` re-sort updated items within their sections
  (100 updates: ~3 ms), with one notification.
  Rebuilds remain for sorted new groups and for removals that would
  reorder unsorted groups.

- Grouping sorted items orders unsorted groups by a short scan of the
  source list instead of a rank lookup per item (JS, 100k sorted items:
  adding a grouping 9.6 → 4.3 ms, `benchmark/grouping_js.dart`).

- `CollectionProjection` no longer filters sections the controller
  already built from filtered items, and `slotIds()` / `forEachRun` let
  renderers index positions per run.

- `Filter.apply` reads its values from a cached list (no set iterator per
  item), and local filter passes run as plain loops.

- Single-item `add`, `remove`, `update` and `upsert` change the structure in
  place instead of rebuilding it: at 100k items (VM, median, with a
  projection listening) 33–53 ms → 0.1–1.1 ms
  (`benchmark/mutations.dart`). Patches produce exactly the rebuilt
  structure (randomized tests compare them); trees, remote sorts or
  filters, multi-value grouping and changes that would reorder unsorted
  groups still rebuild.

- `CollectionController.changes` (`CollectionRebuilt`,
  `CollectionItemInserted`, `CollectionItemRemoved`,
  `CollectionExpansionChanged`) describes each notification;
  `CollectionProjection` applies them in place and reports
  `ProjectionInsert` / `ProjectionRemove` instead of a reset, and no longer
  re-reads anything on selection or loading-state notifications.

- Filter and grouping changes reuse a sorted copy of the items instead of
  sorting again, a direction toggle of the same sort reverses that copy in
  O(n), and the large-list sort compares numbers and pre-lowered strings
  through typed comparators. 100k items, VM median
  (`benchmark/queries.dart`): clear filter 41 → 7.8 ms, add grouping 26 →
  9.8 ms, toggle sort direction 42 → 15.7 ms, set filter 9.5 → 5.5 ms.
- Single-key sorts of numbers or strings use a stable merge sort over typed
  arrays, and sections build their key index lazily (bulk builds skip it;
  patches and lookups avoid it). 100k items, VM median: clear filter 7.8 →
  0.5 ms, toggle sort direction 15.7 → 6.1 ms, add grouping 9.8 → 7.2 ms;
  sorting by a new numeric column 17 → 7 ms, text column 36 → 22 ms;
  find by key ~5 µs.
  The structure is checked against a specified ordering
  (`test/structure_oracle_test.dart`).

- Sliced rebuilds: `CollectionController(sliceThreshold:, sliceBudget:,
  yieldSlice:)` runs filter, sort and grouping rebuilds of large collections
  in slices (merge passes, filter and bucketing chunks), yielding between
  them, restarting on data changes and giving way to newer queries. As
  JavaScript at 100k items the longest uninterrupted block drops from
  13–37 ms to about 4–7 ms (`benchmark/slices_js.dart`). Off by default.
- Item trees rebuild through the same step-able builder: sliced like flat
  collections, and synchronous tree filtering at 100k items drops from 37
  to 22 ms (VM).
- `CollectionProjection(loadMore: true)`: expanded groups and tree branches
  with a child hint that are not exhausted end with a load-more row
  (`loadMoreAt`); `CollectionPagingChanged` reports loading-state changes.
- `CollectionEdits`: undoable field edits (`setField` with read / write,
  for immutable or mutable items), row `add` / `remove`, `transaction`,
  custom `record` steps, dirty tracking against the last `accept`, and
  `revert`; history in mz_foundation's `UndoHistoryStore` (mz_collection now
  depends on mz_foundation).
- `SortManager.sortSliced`, `SortManager.reverseOrder`,
  `FilterManager.hasActiveLocalFilters`.

### Fixed

- Sorting fewer than 1,000 items kept ties in an unspecified order; ties
  now keep source order, like larger lists.

### Added

- Item trees: `CollectionController(parentKeyOf:, initiallyExpanded:)`,
  `isTree`, `parentKeyOf`, `childKeysOf`, `descendantKeysOf`, `selectTree`,
  `treeSelectionStateOf`; `CollectionProjection.treeAt` / `TreeRowInfo`.
  Parent items are rows, expansion is kept by item key, filters keep and
  expand ancestors of matches, siblings sort per level, child hints make
  items expandable before their children load.

### Fixed

- `loadChildren` stored each child twice (in the flat list and again in the
  node) and, on a first page, dropped the node's existing groups from view.
  Children are now stored once; a replace page drops what the node held.

### Changed

- `CollectionProjection` looks positions up in O(1) through a flat run
  index, collapses and expands one section in place instead of rebuilding,
  and reports position edits in `changes`. At 100k items (VM, median):
  random lookup 45 → 6 ns with two group levels, full scan 2.5 → 0.6 ms,
  toggling a group 1.8 → 0.2 ms; build stays under 0.4 ms
  (`benchmark/projection_compare.dart`).

## [0.0.1] - 2025-01-31

### Added

- **CollectionController** - Central controller that owns data and coordinates managers
  - CRUD operations: `add`, `addAll`, `remove`, `update`, `clear`
  - Convenience methods: `upsert`, `upsertAll`, `removeAll`, `removeWhere`, `getAll`
  - Optional data loader for external sources with pagination
  - State serialization for deep linking and persistence

- **FilterManager** - Multi-filter support with expressions
  - Filter modes: any, all
  - Expressions: AND, OR, NOT composition
  - TransformSource: local, remote, combined processing
  - SearchFilter for text search
  - FuzzySearchFilter for Levenshtein-based fuzzy matching

- **SortManager** - Multi-level sorting
  - Sort options: value-based, comparable-based, custom comparator
  - Sort order: ascending, descending, none (tri-state)
  - Schwartzian transform optimization for large lists
  - Multi-key caching for efficient multi-level sorting

- **GroupManager** - Hierarchical grouping
  - Single and multi-value grouping
  - Nested groups with configurable depth
  - Group-level sorting
  - Integration with AggregationManager

- **SelectionManager** - Multi-scope selection
  - Scoped selection sets
  - Tri-state support (selected, not selected, toggle)
  - Batch operations

- **PaginationState** - Pagination tracking
  - Cursor and offset token types
  - Multi-edge support (leading/trailing)
  - Loading state tracking with retry support

- **AggregationManager** - Group-level computations
  - Built-in: count, sum, avg, min, max, first, last
  - Custom aggregation support
  - Integration with SlotManager for header display

- **LinkManager** - DAG relationship support
  - Bidirectional and directional links
  - Path finding
  - Reachability queries

- **Node** - Tree structure for display
  - Expand/collapse support
  - Hybrid recursion (iterative for deep trees)
  - Collapse state serialization
  - Item operations: `upsert`, `upsertAll`, `updateAll`
  - Child operations: `insertChildAt`, `reorderChild`, `swapChildren`
  - Navigation: `next(item)`, `prev(item)` for item traversal

- **SlotManager** - Virtualized list support
  - Efficient index calculations
  - Pre-built or on-demand slot creation
  - Group header and item slots
  - Navigation: `adjacentItem`, `nextItemAfter`, `prevItemBefore` for master-detail
  - `GroupHeaderSlot.groupOptionId` to distinguish tree nodes from synthetic groups
  - `isTreeNode` / `isGroupHeader` convenience getters

### Performance

- Multi-level sorting optimized with full Schwartzian transform
- Hybrid recursion prevents stack overflow on deep trees (10,000+ nodes)
- Filtered item caching minimizes redundant processing
