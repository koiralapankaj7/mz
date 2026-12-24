# Source

Original: `packages/mz_collection` of the mz repository as it was before this
work (read-only reference). File names, `UI_FEATURES.md`, `architecture.md`, `plan.md`,
`todo.md`, `CHANGELOG.md` and `test/benchmark/` come from there unchanged or
nearly so. Formatter-only differences are not listed.

## Library (`lib/src/`)

Sources are grouped in feature folders (2026-10-08): `controller/`,
`query/` (sort, filter, group, search, aggregation), `selection/`,
`structure/` (nodes, links, slots), `paging/`, `core/`, `utils/`.

| File | Change |
| --- | --- |
| `controller/collection_projection.dart` | Added: indexed projection of direct objects and structural headers. Since 2026-10-07 it is the one display projection (PLAN 1b): O(1) position lookup through a flat run index (the original SlotManager's flat-array idea, without per-item slot objects; SlotManager itself was removed in step 6), in-place collapse/expand, and `changes` (`ProjectionReset` / `ProjectionInsert` / `ProjectionRemove`). |
| `controller/collection_edits.dart` | Added: `CollectionEdits` (undoable edits and dirty tracking with an internal bounded undo/redo stack). |
| `controller/collection_overlay.dart` | Added: `CollectionOverlay`, what an application lays over the items it is given, such as edits that are not saved yet. |
| `core/equality_keys.dart` | Added. |
| `utils/list_utils.dart` | Added: internal list helper (not exported). |
| `paging/pagination_adapter.dart` | Added: `CollectionPaginationAdapter` over the pagination library's `Paginator`. |
| `structure/slot_manager.dart` | Rewritten (largest diff in the package). |
| `controller/collection_controller.dart` | Pagination glue to the pagination library (`consumedCount`, response `application`); staged bulk CRUD/diff; stable expansion state; retired keys removed from selection; terminal `dispose()` releases callbacks. |
| `paging/pagination.dart` | Engine (tokens, edges, `PaginationState`, snapshot) re-exported from `pagination.dart` (below); typed `PageRequest`/`PageResponse` stay here. |
| `core/core.dart` | Owner lifecycle: `isDisposed`, `ensureActive()`, terminal `close()`, `addChangeListener`. |
| `structure/node.dart` | Identity-collision check on key change; listeners released on detach. |
| `query/group_manager.dart` | Multi-group criteria (`GroupCriteria`, list query-param parsing); closed-owner guards. |
| `query/sort_manager.dart` | Sort keys extracted once per item before comparing; closed-owner guards. |
| `selection/selection_manager.dart` | `removeKeys` for retired identities; closed-owner guards. |
| `query/filter_manager.dart` | Closed-owner guards; `restoreState` converts untyped snapshot values to each filter's type. |
| `query/aggregation.dart`, `structure/link_manager.dart` | Closed-owner guards (`ensureActive()`); link manager clears its maps when disposed. |
| `query/fuzzy_search.dart` | Formatter only. |
| `lib/mz_collection.dart` | Exports the added public files. |

The original's empty `lib/src/reorder/` directory is not carried over.

## Tests

The original `test/src/*_test.dart` files are now directly under `test/`
(unchanged apart from an extra lint suppression in
`collection_controller_test.dart`, `filter_manager_test.dart` and
`group_manager_test.dart`); `test/benchmark/` is
unchanged.

Tests added for the changes above: `collection_controller_identity_test.dart`,
`collection_controller_processing_test.dart`,
`collection_controller_staging_test.dart`, `manager_lifecycle_test.dart`,
`node_admission_test.dart`, `pagination_adapter_test.dart`,
`pagination_engine_test.dart`, and `test/benchmark/browser_fixture_test.dart`,
`test/benchmark/processing_profile_test.dart` (for `benchmark/support/`).
Every other test file in `test/` was added here as well; `readme_test.dart`
runs the README snippets.

## Pagination library (`lib/pagination.dart`, `lib/src/pagination/`)

Was the `mz_pagination` package until 2026-10-08, folded in unchanged
(history kept by `git mv`): `lib/mz_pagination.dart` became
`lib/pagination.dart`, `lib/src/{model,paginator}/` became
`lib/src/pagination/{model,paginator}/`, its tests `test/pagination/`, its
benchmarks `benchmark/pagination/`, its gallery the example's Pagination
section (`example/lib/pagination/`, tests in `example/test/pagination/`) and
its CLI example `example/bin/paginate.dart`. Its skill is
`skills/mz-collection-pagination-requests`.

Original: stash `8adcc8b33489f3af874a25c003df58974c827329`. The paginator was
the part-library `lib/src/mz_paginator/mz_paginator.dart`; it used the tokens,
state and request types vendored in `lib/src/mz_collection/`.

| Original | Package file | Change |
| --- | --- | --- |
| `mz_paginator/mz_paginator.dart` (library) | `lib/pagination.dart` | Pure-Dart imports only (`listen` via `ChangeListenable`, `meta`); Flutter parts moved out (below). |
| `mz_paginator/page_errors.dart` | `lib/src/pagination/model/page_errors.dart` | `PageRequest` -> `PaginationRequest`. |
| `mz_paginator/page_store.dart` | `lib/src/pagination/paginator/page_store.dart` | `items` is an unmodifiable view; `dispose()` clears items and ignores late writes. |
| `mz_paginator/paginator.dart` | `lib/src/pagination/paginator/paginator.dart` | `PaginationRequest` input; optional caller-owned `triggers:` state and `reset(triggerIds:)`; protected `applyResponse` seam; reset/cancel retire a global epoch so stale completions cannot collide with new generations; disposal releases owned store/state and error/generation maps. |
| `mz_collection/pagination.dart` | `lib/src/pagination/model/pagination_state.dart` | Tokens, edges, `LoadingStatus`, `EdgeState`, `PaginationState` and snapshot kept; `ChangeListenable` (`listen.Listenable`) notification; closed owned state releases its maps and rejects late writes. |
| `mz_collection/pagination_request.dart` | `lib/src/pagination/model/pagination_request.dart` | `PageResponse<T>` kept; typed `PageRequest` (search/filter/sort/groups) stays in mz_collection; added minimal `PaginationRequest` interface and `BasicPaginationRequest`. |
| `mz_paginator/pagination_scope.dart`, `pagination_dispatch.dart`, `pagination_trigger.dart` | root `lib/src/pagination/` (collection_view) | Flutter widgets; not in this package. |

`page_errors_test.dart`, `page_store_test.dart` and `paginator_test.dart` in
`test/pagination/` are the original pure-Dart suites from
`test/src/mz_paginator/`; only imports and `PageRequest` ->
`BasicPaginationRequest` construction changed. The original Flutter suites
are in the root `test/pagination/` (collection_view). The other files there
(`pagination_library_test.dart` was `mz_pagination_test.dart`) and the
disposal tests in `benchmark/pagination/test/` cover the changes above.

## Not original

`example/` (Flutter playground; the original example's demos are not ported;
`example/bin/paginate.dart` is the pagination walkthrough) and `benchmark/`
(processing and lifecycle hosts used by `tool/performance`, see
`benchmark/README.md` and `benchmark/pagination/README.md`).
