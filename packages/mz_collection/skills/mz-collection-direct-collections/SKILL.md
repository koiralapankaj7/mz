---
name: mz-collection-direct-collections
description: Manage direct domain objects using mz_collection keyed mutation, independent query managers, structural projections, selection and legacy pagination adapters.
---

# Direct domain collections

Use `package:mz_collection/mz_collection.dart` in Dart 3.11.5 or later. The package is 100% pure Dart (VM, Web JS, WASM) with only `listen` and `meta` as runtime dependencies (`ChangeListenable` implements `listen.Listenable`). Keep domain objects as `T`; provide a stable string `keyOf`. Never introduce CVItem or another mandatory entity wrapper.

## Additional query, export, and scheduling libraries

- **Value filters & parsing**: `ValueFilter` (`contains`, `startsWith`, `endsWith`, `blank`, `notBlank`, `values`, `range`, `compare`, `boolean`, `where`, `all`, `any`, `not`), `FieldFilter<T>`, `ValueFilterParser`, and `FilterManager.countValues` (`distinctValues`).
- **In-grid search & highlight rules**: `CellSearch<T>.collection(...)` (per-item text cache, incremental updates) and `HighlightRules<T, S>.collection(...)` (field statistics, `barFraction`, JSON round-trip). Always call `dispose()` on both at ownership end.
- **Select all**: `CollectionController.selectAll(where:)` selects the items shown now, never one that comes later. `replaceAll(items, keepSelection: true)` keeps selected items that a server search leaves out, and `selection.select(key, item: item)` keeps one item with its key (`itemOf`).
- **Inverted selection & series fill**: `SelectionManager.selectAllExcept` selects every row of the query, loaded or not, until the remote filter changes (`isInverted`, `excludedKeys`, `selectedCount`) and `fillSeries<T>(values, count)` (continues the cell values themselves: numbers, dates with their time of day and calendar months, and texts).
- **Reactive streams & local DB**: `CollectionController.bindStream` (`id`, `diff`, `equals`, `coalesce`) for snapshot streams (Drift `.watch()`, Firestore), `bindEvents` + `CollectionStreamEvent` (`CollectionStreamReplace`, `CollectionStreamUpsert`, `CollectionStreamRemove`, `CollectionStreamDiff`, `CollectionStreamClear`) for action/delta streams, and `unbindStream`/`unbindStreams`/`activeStreamCount` (auto-cancelled on `dispose()`).
- **Spreadsheet export (`package:mz_collection/export.dart`)**: `ExportGrid` / `ExportCell` with `toCsv`, `toTsv`, `toHtml` (formula escaping), and `toXlsx`.
- **Timeline scheduling (`package:mz_collection/scheduling.dart`)**: `Schedule<K>`, `ScheduleTask<K>`, `ScheduleLink<K>` (dependency conflicts, critical path, cascade moves; imports only `meta` + Dart SDK).

## Mutation and layout

Use `addAll` for first-wins insertion, `upsertAll` for last-wins replacement, `insert` and `move` for source order, `replaceAll` for replacement, and `applyDiff` for one coherent update. Updates retain their key; changing identity throws. Bulk admission consumes input once and stages the new projection before committing. Single-item `add`, `remove`, `update` and `upsert` patch the structure in place (about 0.1–1 ms at 100k items), and so do pages: `addAll` merges new items into their sections, `removeAll` / `removeWhere` compact by index, `upsertAll` / `applyDiff` re-sort updated items within their sections (a page of 100 at 100k items: 2–8 ms), each with one notification. They rebuild instead when the collection has remote sorts or filters or multi-value grouping, when a page is more than a quarter of the items, or when the change would create a sorted group or reorder unsorted groups. Item trees without an active filter patch single edits in place too (moves keep the subtree); removing an item that has children rebuilds. Use bulk admission for many writes.

Use independent FilterManager, SortManager and GroupManager instances when queries are shared. CollectionController borrows those managers. Use CollectionProjection for indexed direct-object access: `isHeader`, `headerAt`, `getItem`, `depthAt`, `indexOfKey`, `slotKindAt` (`ProjectionSlotKind`), `sectionEndIndexAt`, and `revealKey` (plus `CollectionController.expandToKey` to expand ancestor groups/branches). Headers are structural metadata; item getters return the original T. Collapsed groups hide their items without removing source data or selected keys. For staged cell edits, use `CollectionEdits.dirtyFieldsOf` to inspect modified fields per key.

For renderers, read `changes` after each projection notification: `ProjectionReset` means re-read everything; `ProjectionInsert` / `ProjectionRemove` (from collapsing or expanding one section) say which positions moved. Position lookups are O(1). To index positions, walk `projection.forEachRun` (runs of positions sharing a kind and section) and read every id at once with `projection.slotIds()` instead of calling `slotIdAt` per position.

For item trees pass `parentKeyOf` (null for roots) and optionally `initiallyExpanded`. Every item is a row; `projection.treeAt(i)` gives depth, whether it is a branch and whether it is expanded, and `expand` / `collapse` / `toggleCollapse` take the item key. Filters keep the ancestors of matches and expand them; sorting orders siblings per level; grouping is ignored. `loadChildren(key)` records children without a parent key under `key`; a `childHints` entry makes an item expandable before its children load. Use `selectTree` and `treeSelectionStateOf` for cascading, tri-state selection.

For large collections pass `sliceThreshold`: filter, sort and grouping changes then rebuild in slices and the structure updates when the rebuild ends. Check `isRebuilding`, await `whenSettled()` (it completes with the error when the rebuild throws) or call `settle()` to finish synchronously before an edit that needs the final structure.

## Ownership and compatibility

Dispose CollectionController, CollectionProjection and CollectionEdits at their ownership boundary; disposal is terminal (later writes, loads and registrations throw a StateError, reads are empty, and a projection over a disposed controller reads as empty). Use `close()` for independently owned managers: it is terminal, releases listeners and rejects later mutations/registrations. Legacy manager `dispose()` intentionally permits reuse; do not use that behavior to design new ownership. Dispose borrowed managers only when their owner ends.

Collection pagination conveniences use the recovered original paginator for request ownership, generation retirement, errors and retries. Reset/disposal retires in-flight applications; late results cannot mutate a new generation. Response application can explicitly prepend or replace. PageTokens are caller-defined continuations: set nextToken explicitly from the server, independent of returned item count or collection length. A missing nextToken or EndToken exhausts the edge. consumedCount remains legacy metadata and does not automatically synthesize the next token. PageRequest forwards every active group criterion with depth/order and opaque extra context for nested group/node loading. Keep core mutation algorithms independent of page transports. To drive the paginator on its own (without a CollectionController), import `package:mz_collection/pagination.dart`; the `mz-collection-pagination-requests` skill covers it.

## Executable example

```dart
import 'package:mz_collection/mz_collection.dart';

typedef Invoice = ({String id, int amount});

void verifyDirectCollection() {
  final first = (id: 'a', amount: 10);
  final second = (id: 'b', amount: 20);
  final controller = CollectionController<Invoice>(keyOf: (item) => item.id)
    ..addAll([first, second]);
  final projection = CollectionProjection<Invoice>(controller: controller);
  try {
    if (!identical(projection.getItem(0), first)) {
      throw StateError('Projection lost entity identity');
    }
    controller.selection.select('b');
    controller.applyDiff(
      upserts: [(id: 'a', amount: 30)],
      removals: ['b'],
    );
    if (controller['a']?.amount != 30 || controller.selection.count != 0) {
      throw StateError('Mutation or selected-key cleanup failed');
    }
    if (projection.totalSlots != 1) {
      throw StateError('Projection did not react to source changes');
    }
  } finally {
    projection.dispose();
    controller.dispose();
  }
}
```

Run `dart test` and `dart analyze`. Test the Flutter playground separately. VM processing measurements do not establish Chrome frame cadence; request isolated release measurements with hardware, refresh rate, workload and heap teardown evidence before claiming performance acceptance.
