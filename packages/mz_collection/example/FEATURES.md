# mz_collection feature checklist

Every public feature of `package:mz_collection/mz_collection.dart` and
`package:mz_collection/pagination.dart`, mapped to the gallery page that
demonstrates it. Page ids match the navigation
(`lib/shell/feature_catalog.dart`); the smoke test
(`test/gallery_test.dart`) opens each page and runs one action on it. The
navigation search finds every name in backticks below
(`lib/shell/feature_api_names.dart`, kept in step with this file by
`test/feature_index_test.dart`).

Sources inventoried: the library exports, `lib/src/**`, README, CHANGELOG,
the bundled skills (`skills/mz-collection-direct-collections`,
`skills/mz-collection-pagination-requests`) and
`plan.md`. Items from `plan.md` that are not public API any more
(CollapseManager, ReorderManager, the `Entities` wrappers) are listed at the
end.

## Data (`crud`, `edits`, `playground`)

| Feature | Page |
| --- | --- |
| Direct domain objects, `keyOf`, O(1) `controller[key]`, `containsKey`, `getAll` | crud |
| `add`, `addAll` (first wins), `insert`, `prependAll` | crud |
| `update` (identity must be preserved → `ArgumentError`) | crud |
| `upsert`, `upsertAll` (last wins) | crud |
| `remove`, `removeAll`, `removeWhere`, `clear` | crud |
| `move`, `replaceAll`, `applyDiff` | crud |
| `sourceItems` vs `items` / `length` / `isEmpty` | crud |
| `changes`: `CollectionRebuilt`, `CollectionItemInserted`, `CollectionItemRemoved`, `CollectionSectionMoved` (in-place patches) | crud (log) |
| Dart records as items, all managers together, 100–100k rows | playground |
| `CollectionEdits.setField` (read / write pairs, immutable items) | edits |
| `CollectionEdits.setFields`, `ItemField`, `FieldChange` (several cells in one step) | edits |
| `CollectionEdits.add` / `remove` rows | edits |
| `transaction`, `record` (custom undoable step) | edits |
| `undo`, `redo`, `canUndo`, `canRedo`, `maxEntries` | edits |
| `isDirty`, `dirtyKeys`, `removedKeys`, `isDirtyAt(key, field)` | edits |
| `accept`, `revert` | edits |

## Query (`sorting`, `filtering`, `search`, `grouping`, `remote`)

| Feature | Page |
| --- | --- |
| `ValueSortOption` (incl. `nullsLast`) | sorting |
| `ComparableSortOption` / `SortOption.withComparable` | sorting |
| `ComparatorSortOption` with secondary comparator and `secondarySortOrder` | sorting |
| `CustomSortOption`, `SortValue`, `setCurrentIndex` | sorting |
| Multi-key chains: `add`, `setCurrent` (reset + toggle), `removeFromChain`, `clearSorts` | sorting |
| Tri-state vs two-state toggle (`toggleOrder(triState:)`, `SortOrder.toggle`) | sorting |
| `setSortOrder`, `currentOrder`, `sortString`, `onSortChanged` | sorting |
| Stable ties (source order) | sorting |
| `Filter` values: `add`, `remove`, `toggle`, `clear`, `setAll`, `contains`, `onChanged` | filtering |
| `FilterMode.any` / `FilterMode.all`, `singleSelect` | filtering |
| `FilterManager` `CompositionMode.and` / `or`, `onChanged`, `getFilter`, `add` / `remove` filters, `clear` | filtering |
| `FilterExpression`: `.ref`, `&`, `|`, `~`, `FilterAnd`, `FilterOr`, `FilterNot`, `FilterAlways`, `FilterNever`, `setExpression` | filtering |
| `localFilters`, `remoteFilters`, `hasActiveLocalFilters` | filtering, remote |
| `SearchFilter` (substring, `matchEmptyValues`, `SearchFilter.matches`) | search |
| `FuzzySearchFilter` (`maxDistance`, `minSimilarity`, `FuzzyMatchStrategy`, `caseSensitive`) | search |
| `levenshteinDistance`, `damerauLevenshteinDistance`, `similarity`, `findBestMatch`, `findAllMatches`, `findBestSubstringMatch`, `findAllSubstringMatches` | search |
| `GroupOption` (single value), `keyBuilder`, `label` | grouping |
| Nested groups by `order`, `GroupManager.reorder`, `setAll`, `clear`, `enabled` | grouping |
| Group ordering via `sortOption`; item order inside groups via `SortManager` | grouping |
| Null group value keeps the item in its parent (folder-like) | grouping |
| `GroupOption.multi` (multi-value) | grouping, projection |
| Collapse: header tap, `collapseAll`, `expandAll`, `collapseToLevel`, `collapseWhere`, `controller.setExpanded` | grouping |
| `GroupInfo.value` / `label` / `option`, `groupPathOf`, `sectionOf` | grouping |
| `TransformSource.remote` / `combined` filters and sorts, `SearchFilter.remote` | remote |
| `PageRequest.filters` / `sort` / `search` / `groups`, `toQueryParams`, `fromQueryParams`, `hasFilters`, `hasSort`, `hasSearch`, `isInitialLoad` | remote |
| `FilterCriteria`, `SortCriteria`, `GroupCriteria` | remote, group-paging (log) |

## Selection (`selection`, `tree`)

| Feature | Page |
| --- | --- |
| `select` (toggle / yes / no), single vs multi selection | selection |
| Scopes (`scope:`), `scopes`, `countAllIn`, `allSelectedIn`, `allSelected`, `count` | selection |
| `selectAll` (yes / no / toggle), `clear`, `clearAll` | selection |
| `countIn`, `selectedIn`, `stateOf` → `SelectionState` (tri-state group checkbox) | selection |
| Removed items drop their selected keys | selection |
| Caller-owned `SelectionManager` passed to the controller | selection |
| `SelectionSnapshot` (`captureState`, `restoreState`, query string) | selection |
| Tree selection: `selectTree`, `treeSelectionStateOf`, `stateOfTree`, `countInTree` | tree |

## Trees (`tree`, `lazy-tree`)

| Feature | Page |
| --- | --- |
| `parentKeyOf`, `isTree`, `initiallyExpanded` | tree |
| `treeAt` → `TreeRowInfo` (depth, isBranch, isExpanded) | tree, lazy-tree |
| `expand`, `collapse`, `toggleCollapse` by item key, `expandAll`, `collapseAll` | tree |
| Filtering keeps and expands ancestors of matches | tree |
| Sorting per sibling level | tree |
| Tree edits: add child, rename, move to another parent, remove a branch | tree |
| `childKeysOf`, `descendantKeysOf`, `parentKeyOf(item)` | tree |
| Lazy children: `childHints`, `loadChildren`, `refreshChildren`, `mayHaveChildren` | lazy-tree |
| Children without a parent key recorded under the loaded node | lazy-tree ("omit parent ids") |
| Per-node paging with load-more rows, per-node loading / error state, retry | lazy-tree |

## Projection (`projection`)

| Feature | Page |
| --- | --- |
| `totalSlots`, `isHeader`, `headerAt`, `getItem`, `depthAt`, `sectionAt` | projection |
| `slotIdAt`, `slotIds()`, `forEachRun`, `uniqueItemCount`, `version` | projection |
| `indexOfKey`, `nextItemAfter`, `prevItemBefore`, `adjacentItem` | projection |
| `changes`: `ProjectionReset`, `ProjectionInsert`, `ProjectionRemove` | projection (log), grouping |
| `aggregatesAt` | projection, aggregation |
| `loadMore: true`, `loadMoreAt` | lazy-tree, group-paging |
| `rebuild()` | projection |

## Pagination (`pagination`, `group-paging`, `lazy-tree`, `remote`)

| Feature | Page |
| --- | --- |
| `dataLoader` / `DataLoader`, `defaultPageSize`, `load`, `refresh` | pagination |
| `PageToken.offset`, `PageToken.cursor`, `PageToken.end`, `OffsetToken`, `CursorToken` | pagination |
| Both edges: `PaginationEdge.trailing` (append), `PaginationEdge.leading` (prepend) | pagination |
| `PageResponse` (`nextToken`, `totalCount`, `consumedCount`, `childHints`, `application`) | pagination |
| `PageApplication` override (append / prepend / replace) | pagination |
| Errors and retry; concurrent `load` calls share one request; `refresh` / `clear` retire a request in flight | pagination |
| `load(extra:)` | pagination |
| `PaginationState` (`getState` → `EdgeState`, `LoadingStatus`, `canLoad`, `isLoading`, `hasError`, `getError`, `isExhausted`, `isAnyLoading`, `hasHint`) | pagination, lazy-tree, group-paging |
| `PaginationSnapshot` | pagination |
| Standalone `CollectionPaginationAdapter` | pagination |
| Per-group paging with group child hints and `loadChildren(groupId)` | group-paging |
| `CollectionPagingChanged` | pagination (log) |

## Pagination engine (`package:mz_collection/pagination.dart`)

The request engine `mz_collection.dart` builds its paging on, usable on its
own (formerly the `mz_pagination` package). Its pages follow `group-paging`
in the Pagination section. Every page drives a fake server
(`lib/pagination/data/fake_server.dart`) with latency, random/one-shot
failures, empty pages, item count and cursor mode in its control panel.
`test/pagination/` opens every page in light and dark, wide and narrow, and
in right-to-left at 2x text, and runs focused checks of the feed,
generations, ownership and trigger pages. The pure-Dart walkthrough is
`bin/paginate.dart` (`dart run bin/paginate.dart` from `example/`).

### Paginator lifecycle

| Feature | Page |
| --- | --- |
| End-to-end manual flow with retry: `Paginator.manual`, `onStart`, `onComplete`, `onError`, `PageError`, `PageRetryCallback`, `reset` | ticket-feed |
| Manual ("Load more") pagination: `ManualPaginator`, `Paginator.manual`, `isEnabled`, `hasMore`, `hasMoreFor`, `isLoading`, `currentOffset` | manual-paginator |
| Scroll-driven pagination at both edges: `InfinitePaginator`, `Paginator.infinite`, `hasPrev`, `direction`, leading prepend | infinite-paginator |
| Stale-result fencing: `onStart` generations, `onComplete(generation:)`, `onError(generation:)`, `cancel(key:)`, `cancel()`, `reset()`, protected `isStale` / `bumpGeneration` | generations |
| Errors and retry: `PageError` (`request`, `asyncError`, `onRetry`, `debugKey`, `copyWith`, `error`, `stackTrace`), `error(key:)`, `hasError(key:)`, `invalidate`, `invalidateGeneration`, `isEnabled` | errors-retry |
| Custom application and keying: protected `applyResponse`, protected `keyFor`, `onComplete(isDirty: false)`, `notifyListeners`, `currentOffset`, `maxOffset`, `isFirstOffset`, `isLastOffset` | offsets-application |
| Reset, dispose and ownership: `reset(isDirty:, debugKey:, triggerIds:)`, `dispose`, `isDisposed`, owned vs injected `store` / `triggers`, `onStart` after dispose returns null | reset-dispose |
| Trigger state owned by a paginator: `Paginator.triggers` | trigger-lazy-tree, reset-dispose |

### Storage

| Feature | Page |
| --- | --- |
| Listenable direct-object store: `PageStore` (`addResponse(prepend:, isDirty:, key:)`, `clear(isDirty:)`, `items` live view, `itemCount`, `isEmpty`, `isNotEmpty`, `dispose`, listeners) | page-store |

### Requests, responses, tokens and edges

| Feature | Page |
| --- | --- |
| Tokens: `PageToken` (`isEnd`, `isEmpty`, `hasMore`, `PageToken.offset`, `PageToken.cursor`, `PageToken.empty`, `PageToken.end`), `EmptyToken`, `OffsetToken` (`offset`, `total`, `hasMoreItems`), `CursorToken`, `EndToken`, custom `PageToken` subclass | tokens |
| Requests: `PaginationRequest` (custom typed implementation), `BasicPaginationRequest` (`edge`, `token`, `limit`, `extra`) | requests-responses |
| Responses and loaders: `PageResponse` (`items`, `nextToken`, `totalCount`, `childHints`, `hasMore`, `isEmpty`, `hasChildHints`, `toString`), `PageResponse.empty`, `PageLoader` | requests-responses |
| Edges: `PaginationEdge` (`leading`, `trailing`, `top`, `bottom`, `left`, `right`, `none`, custom ids, equality) | edges, infinite-paginator, trigger-lazy-tree |

### Trigger-scoped state

| Feature | Page |
| --- | --- |
| Per-id loading state machine: `PaginationState` (`register`, `registerAll`, `unregister`, `isRegistered`, `ids`, `count`, `startLoading`, `complete`, `fail`, `reset(keepHint:)`, `resetAll(keepHints:)`, `getState`, `getToken`, `canLoad`, `isLoading`, `hasError`, `isExhausted`, `getError`, `isAnyLoading`, `isAllExhausted`, `loadableIds`, `addEdge`, `addEdges`, `removeEdge`, `hasEdge`, `addChangeListener`, `removeChangeListener`, `notifyChanged`, `close`, `toString`), `EdgeState` (`canLoad`, `isLoading`, `hasError`, `isExhausted`, `retryCount`, `copyWith`), `LoadingStatus` | pagination-state |
| Hints and lazy children: `setHint`, `setHints`, `getHint`, `hasHint`, `clearHint`, `hintedIds`, `TriggerPageError` (`triggerId`, `onRetry`), `PaginationEdge.none` with `extra` | trigger-lazy-tree |
| Serialization: `captureState`, `restoreState`, `PaginationSnapshot` (`fromOffsets`, `fromJson`, `toJson`, `fromQueryString`, `toQueryString`, `empty`, `[]`, `edgeIds`, `offsets`, `length`, `isEmpty`, `isNotEmpty`, equality), `PaginationState(ids:)` | pagination-snapshots |

## Analysis and scale (`aggregation`, `large`)

| Feature | Page |
| --- | --- |
| `Aggregation.count`, `sum`, `average`, `min`, `max`, `first`, `last`, `distinct`, `percentage` | aggregation |
| Custom `Aggregation` (median), `AggregationManager.add` / `remove` | aggregation |
| `AggregateResult` (`get`, `entries`), `aggregate`, `aggregateGroups`, `getAggregation` | aggregation |
| `sliceThreshold`, `sliceBudget`, `yieldSlice` | large |
| `isRebuilding`, `whenSettled`, `settle` | large |
| 100k items: sort, direction flip, filter, grouping, search, single-item patches (timed) | large |

## State, structure and core (`snapshots`, `links`, `node`, `lifecycle`)

| Feature | Page |
| --- | --- |
| `captureState`, `restoreState`, `CollectionSnapshot` JSON and query string, `empty`, `copyWith`, `isEmpty` | snapshots |
| `FilterSnapshot`, `SortSnapshot`, `GroupSnapshot`, `CollapseSnapshot` | snapshots |
| `LinkManager`, `NodeLink` (type, `LinkDirection`, metadata) | links |
| `getLinkedNodeIds`, `getReachableNodes`, `findPath`, `findAllPaths`, `areLinked`, `getLinkBetween`, `linkCount`, incoming / outgoing links | links |
| `removeAllForNode`, `removeAllOfType`, `remove`, `clear`, `types`, `linkedNodes` | links |
| `Node<T>` items (`add`, `sort`, `remove`, `upsert`) and children (`addChild`, `moveTo`, `reorderChild`, `sortChildren`, `detach`) | node |
| Node collapse (`toggle`, `collapseToLevel`, `expandAll`, `expandToThis`, `captureCollapseState`, `restoreCollapseState`) | node |
| Node queries (`findNodeByKey`, `flattenedItems`, `pathFromRoot`, `leaves`, `findAllItems`, `clone`, `height`, `depth`) | node |
| Terminal `dispose()` for controller / projection; manager `dispose()` (reusable) vs `close()` (terminal) | lifecycle |
| `ChangeListenable`, `Tristate` / `resolve` / `toTristate`, `TransformSource` | lifecycle |

## Not public API

`plan.md` describes a `CollapseManager`, a `ReorderManager` and entity
wrappers. They are not exported: collapse lives on `Node` and the
projection, reordering is `move` / `insert`, and items are direct objects
(ADR-003). Typedef aliases (`SortByString`, `GroupByString`, ...) and the
callback typedefs are used implicitly by the pages above.

## Library bugs found while building the gallery

All six are fixed (2026-10-08, regression tests in
`test/gallery_regressions_test.dart`); the pages keep their repro actions,
which now show the fixed behaviour.

1. **Tri-state sort cycle returns to a wrong order** (sorting page).
   `lib/src/controller/collection_controller.dart:939` builds the sort
   chain from `option.ascending`, which is false for both `descending` and
   `none`; `_onSortChanged` (line ~1061) then treats none → ascending as a
   direction flip and reverses the cached source-order list instead of
   sorting. Repro: values 3,1,2,5,4 sorted ascending; `toggleOrder()` three
   times (↓, none, ↑) shows `4,5,2,1,3` instead of `1,2,3,4,5`.
2. **`Filter.toggle` ignores `singleSelect`** (filtering page,
   "toggle on single-select"). `lib/src/query/filter_manager.dart:653`:
   `toggle('Lead'); toggle('Senior')` on a single-select filter (and on
   every `SearchFilter` / `FuzzySearchFilter`) leaves both values selected;
   `add` clears first.
3. **`SelectionManager.select(..., state: Tristate.no)` leaves an empty
   scope** (selection page, "select(no) on empty scope").
   `lib/src/selection/selection_manager.dart:261` creates the scope set
   before the no-op return, so `isEmpty` is false, `isNotEmpty` true and
   `scopes` lists a scope with no keys.
4. **`CollectionEdits.remove` forgets earlier field edits** (edits page,
   "remove-after-edit repro"). `lib/src/controller/collection_edits.dart:143`
   drops the row's original field values; undoing the removal restores
   the edited row as clean (`isDirtyAt` false), and undoing the field edit
   afterwards marks the restored original value as dirty.
5. **Any filter change refreshes when a remote filter is registered**
   (remote page, "role Senior (local)").
   `lib/src/controller/collection_controller.dart:1037` checks
   `remoteFilters.isNotEmpty`, which counts registered remote filters even
   when the change was to a local filter (and even when every remote
   filter is empty), so a local-only change triggers a server refresh.
6. **`LinkDirection.incoming` behaves like `outgoing`** (links page).
   `lib/src/structure/link_manager.dart:243` `canTraverseFrom` only
   special-cases bidirectional: an incoming link a→b is traversable from a
   (`getLinkedNodeIds('a') == ['b']`) and not from b, the opposite of its
   documentation ("from target to source only").

## Library bugs found by playtesting the web build

Fixed 2026-10-08, regression tests in `test/gallery_regressions_test.dart`
(and `test/sort_manager_test.dart` for 7).

7. **A `none` sort orders 1,000+ items descending** (playground, large):
   the typed fast paths of `SortManager.sort` / `sortSliced` read
   `!option.ascending` as descending, so a tri-state cycle ↑ ↓ – showed ↓
   twice on big lists.
8. **`CollectionProjection.collapseToLevel(1)` collapsed the top level**
   (grouping): it passed the level to `root.collapseToLevel`, which counts
   the root as level 0.
9. **A remote sort toggle sent two requests, clearing it sent none**
   (remote): `setCurrent` on the primary sort notified twice, and the
   controller refreshed only while a remote sort was active.
10. **A snapshot of a clean controller restored nothing** (snapshots):
    `toJson` dropped the empty filter map and `fromQueryString('')`
    returned `CollectionSnapshot.empty()`.
11. **Removing a bidirectional link left both nodes indexed** (links):
    `linkedNodes`, `sourceNodes` and `targetNodes` kept them.
12. **Grandchild nodes reported a stale depth** (node): `addChild`,
    `insertChildAt`, `addChildren`, the `children:` argument and the
    remove methods updated only the top node of the subtree.

## Library bugs found by the second playtest

Fixed 2026-10-08, regression tests named in each entry.

13. **Item-tree parent cycles vanished silently** (tree, "move under f1"
    on f0): an `update` that made an item its own ancestor dropped the
    whole cycle from the tree. It now throws an `ArgumentError` naming
    the loop and leaves the collection unchanged (`item_tree_test.dart`).
14. **Flipping a comparator sort reversed its secondary order** (sorting,
    seniority + joined, then `toggleOrder`): the controller reversed its
    cached order (`gallery_regressions_test.dart`).
15. **`refresh` kept the paging of loaded children** (lazy-tree: expand a
    folder, "refresh roots", expand again; group-paging: load more,
    refresh, load more): the next `loadChildren` skipped the first page
    for good, and a child page in flight still landed
    (`item_tree_test.dart`).
16. **`refreshChildren` ignored `extra`** (`item_tree_test.dart`).
17. **`Node.addChild` of itself or an ancestor overflowed the stack**
    (node) (`gallery_regressions_test.dart`).
18. **`CustomSortOption.setCurrentIndex` threw on an option without
    values** and still worked after `close` (`sort_manager_test.dart`).
19. **A restored selection kept keys of missing items** (snapshots,
    playground): `restoreState` now drops them unless the collection is
    empty or has a `dataLoader` (`collection_controller_test.dart`).

## Library bugs found by the third playtest

Fixed 2026-10-08, regression tests named in each entry. A seeded
model-based fuzz test (`paging_race_fuzz_test.dart`) and a snapshot
round-trip property test (`snapshot_round_trip_test.dart`) found most of
the paging and state ones.

20. **A failed background refresh escaped as an uncaught error** (a
    remote filter, search or sort change whose refresh fails)
    (`paging_races_test.dart`).
21. **A load after a failed refresh appended to the stale rows** (and
    after `restoreState` reset an exhausted edge): two queries' rows mixed
    (`paging_races_test.dart`).
22. **Children loaded while a refresh was in flight were lost** (lazy-tree:
    expand a folder right after "refresh roots"): the refresh's first page
    dropped them while their paging went on (`paging_races_test.dart`).
23. **A child page for a node that had left the collection left orphan
    rows**, and **`refreshChildren` kept children hidden by a local
    filter and the old order of the others** (`paging_races_test.dart`).
24. **Sorts without an order fell out of the chain on `restoreState`**
    (sorting: cycle a tri-state sort to none, capture and restore)
    (`snapshot_round_trip_test.dart`).
25. **`FuzzySearchFilter` matched every value for a one- or two-character
    query** (search: fuzzy on, type "zz") and counted UTF-16 code units
    (`fuzzy_search_test.dart`).
26. **Overlapping `CollectionEdits.undo` / `redo` threw**, and an edit made
    while one was in flight threw after changing the collection
    (`collection_edits_test.dart`).
27. **A custom filter expression was ignored while no filter had values**
    (filtering: the `~department` and `FilterNever` presets showed every
    row) (`gallery_regressions_test.dart`).
28. **Projection expansion changes bypassed the controller**: another
    projection of the same controller kept the old expansion and missed
    items added meanwhile (`projection_expansion_test.dart`).
29. **Section aggregates counted multi-value items once per subsection**
    (projection: enable the tags level, a department's salary sum grew)
    (`gallery_regressions_test.dart`).
30. **Group labels lost the part of a key before a `/`** (`2024/01` showed
    as `01`) (`gallery_regressions_test.dart`).

## Library bugs found by the fourth playtest

31. **`findBestSubstringMatch` / `findAllSubstringMatches` ignored the
    short-query cap** (a one-letter query matched any letter), **could
    split an emoji's surrogate pair**, and threw or misplaced offsets
    when lowercasing changed the text's length (`fuzzy_search_test.dart`).
32. **Snapshot query strings split ids at an encoded `,` or `:` and threw
    on `%`** (snapshots: a selection key `100%` or a group id `a,b`)
    (`query_string_round_trip_test.dart`).
33. **`GroupSnapshot` dropped the group sort direction** (now captured in
    `sortOrders`) (`group_manager_test.dart`).
34. **A leading load after a failed refresh mixed two queries' rows, and
    the second edge's first page dropped the first's** (pagination: both
    edges, refresh fails, load the leading edge) (`paging_races_test.dart`,
    found by the new `paging_race_fuzz_edges_test.dart`, which also
    covers per-group paging and `TransformSource.combined`; the tree fuzz
    now also runs with `initiallyExpanded`).

## Library bugs found by the fifth playtest

35. **`PageRequest.fromQueryParams` threw on a sort or group id containing
    `:`** (so such a request did not survive `toQueryParams`, and a crafted
    `sort=a:b:c` crashed the parser) (`query_string_round_trip_test.dart`).
36. **Snapshot `fromQueryString` threw an `ArgumentError` on raw non-ASCII
    text** such as `selected=é` (`query_string_round_trip_test.dart`,
    found by a 20,000-case property test over every snapshot type).
