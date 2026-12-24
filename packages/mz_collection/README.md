<div align="center">

# mz_collection

**Blazing-fast, pure-Dart collection state management for lists, grids, trees, and tables — filtering, sorting, multi-level grouping, item trees, selection, pagination, aggregation, search, and spreadsheet export.**

[![pub package](https://img.shields.io/pub/v/mz_collection.svg)](https://pub.dev/packages/mz_collection)
[![CI](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml/badge.svg)](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml)
[![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_collection)](https://codecov.io/gh/koiralapankaj7/mz)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)

![Pure Dart](https://img.shields.io/badge/100%25-Pure%20Dart-0175C2?logo=dart&logoColor=white)
![Web & WASM Safe](https://img.shields.io/badge/targets-VM%20%7C%20Web%20JS%20%7C%20WASM-blueviolet)
![Minimal Deps](https://img.shields.io/badge/deps-listen%20%2B%20meta%20only-brightgreen)
![100k Scale](https://img.shields.io/badge/100k%20items-47%20ns%20lookup-orange)

[Features](#features) • [Performance](#performance-100k-items) • [Barrels](#public-barrels) • [Installation](#installation) • [Quick Start](#quick-start) • [Recipes](#recipes) • [AI Skills](#bundled-ai-skills)

</div>

---

> **`mz_collection`** operates directly on your domain objects `T` — no wrapper classes, no Flutter dependency, and only `listen` + `meta` as runtime dependencies. One `CollectionController<T>` drives flat lists, multi-level grouped lists, item trees, and data tables through a single `O(1)`-lookup `CollectionProjection<T>`.

## Platform Support

| Dart VM | Web JS | Web WASM | Android | iOS | macOS / Windows / Linux |
| :---: | :---: | :---: | :---: | :---: | :---: |
| ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>⚡ Built for 120 FPS (100k+ Items)</strong><br />
      In-place single-item &amp; batch patching (~15 µs add/remove at 100k grouped+sorted items), <code>O(1)</code> run-indexed <code>CollectionProjection</code> (47 ns key lookup), and optional <code>sliceThreshold</code> time-sliced rebuilds so large queries never drop frames.
    </td>
    <td width="50%" valign="top">
      <strong>🔍 Rich Filtering, Fuzzy Search &amp; Grid Find</strong><br />
      Composable <code>FilterManager</code>, typed <code>ValueFilter</code> / <code>FieldFilter</code> + parser, Levenshtein <code>FuzzySearchFilter</code>, incremental <code>CellSearch</code>, and statistical <code>HighlightRules</code> (top/bottom, above/below average, data bars).
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>↕️ Stable Typed Sorting &amp; Multi-Level Grouping</strong><br />
      Schwartzian typed merge sort (<code>Float64List</code> / ASCII fast-path strings), O(n) direction-flip reversal, single &amp; multi-value nested grouping, seeded groups, and live incremental section <code>Aggregation</code>s.
    </td>
    <td width="50%" valign="top">
      <strong>🌳 First-Class Item Trees &amp; Tri-State Selection</strong><br />
      Parent-key item trees (<code>parentKeyOf</code>) with ancestor-preserving filters, sibling sorting, lazy <code>loadChildren</code> + <code>childHints</code>, cascading <code>selectTree</code>, and inverted <code>selectAllExcept</code> selection.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>📄 Generation-Safe Pagination Engine</strong><br />
      Standalone <code>package:mz_collection/pagination.dart</code> with manual &amp; infinite <code>Paginator</code>, offset/cursor <code>PageToken</code>s, leading/trailing edges, race-safe generation retirement, and retryable <code>PageError</code>s.
    </td>
    <td width="50%" valign="top">
      <strong>📊 Spreadsheet Export, Undo Edits &amp; Scheduling</strong><br />
      Staged <code>CollectionEdits</code> with bounded undo/redo, <code>fillSeries</code>, formula-safe CSV/TSV/HTML/XLSX export (<code>export.dart</code>), and pure-Dart timeline dependency scheduling (<code>scheduling.dart</code>).
    </td>
  </tr>
</table>

## Performance (100k Items)

Measured on Dart VM with `dart run benchmark/suite_benchmark.dart` (`100,000` domain items):

| Operation | Median | Throughput |
| --- | ---: | ---: |
| `projection_index_of_key_100k` | **47 ns** | 21.3M ops/s |
| `update_single_100k_grouped_sorted` | **0.005 ms** | 186.7K ops/s |
| `add_single_100k_grouped_sorted` | **0.016 ms** | 63.1K ops/s |
| `remove_single_100k_grouped_sorted` | **0.015 ms** | 67.5K ops/s |
| `upsert_bulk_100_in_100k` | **0.014 ms** | 72.5K ops/s |
| `projection_build_100k` | **0.075 ms** | 13.3K ops/s |
| `tree_expand_branch_100k` / `collapse` | **0.073 ms** | 13.7K ops/s |
| `aggregation_3metrics_100k` | **0.697 ms** | 1.4K ops/s |
| `filter_set_100k` | **2.329 ms** | 429 ops/s |
| `group_add_1level_100k` | **3.611 ms** | 277 ops/s |
| `sort_toggle_dir_100k` | **3.980 ms** | 251 ops/s |

## Public Barrels

| Import | Dependencies | Capabilities |
| --- | --- | --- |
| `package:mz_collection/mz_collection.dart` | `listen`, `meta` | `CollectionController`, `CollectionProjection`, `CollectionEdits`, `CollectionOverlay`, `FilterManager`, `ValueFilter`, `SortManager`, `GroupManager`, `SelectionManager`, `AggregationManager`, `CellSearch`, `HighlightRules`, `fillSeries`, and paging types |
| `package:mz_collection/pagination.dart` | `listen`, `meta` | Standalone `Paginator`, `PageStore`, `PaginationState`, `PageToken`, `PaginationRequest`, `PageError` (never imports collection code) |
| `package:mz_collection/export.dart` | `meta` | `ExportGrid` / `ExportCell` — formula-safe CSV, TSV, HTML, and XLSX workbook generation |
| `package:mz_collection/scheduling.dart` | `meta` | `Schedule`, `ScheduleTask`, `ScheduleLink` — timeline dependency conflicts, critical path, and cascading moves |

## Installation

```sh
dart pub add mz_collection
```

Or add it to your `pubspec.yaml`:

```yaml
dependencies:
  mz_collection: ^0.2.0
```

## Quick Start

All snippets below are compiled and verified on Dart VM and Chrome in `test/readme_test.dart`:

```dart
import 'package:mz_collection/mz_collection.dart';

typedef Task = ({String id, String title, String team, int priority});

void runQuickStart() {
  final controller = CollectionController<Task>(
    keyOf: (t) => t.id,
    sort: SortManager<Task>(
      options: [
        ValueSortOption<Task, int>(
          id: 'priority',
          sortIdentifier: (t) => t.priority,
          sortOrder: SortOrder.ascending,
        ),
      ],
    ),
    group: GroupManager<Task>(
      options: [
        GroupOption<Task, String>(id: 'team', valueBuilder: (t) => t.team),
      ],
    ),
  );

  final projection = CollectionProjection<Task>(controller: controller);

  controller.addAll([
    (id: 't1', title: 'Ship v1', team: 'Core', priority: 2),
    (id: 't2', title: 'Fix leak', team: 'Core', priority: 1),
    (id: 't3', title: 'Write docs', team: 'DX', priority: 1),
  ]);

  // Flat slot view: group headers + sorted items in O(1) per slot.
  assert(projection.totalSlots == 5); // 2 group headers + 3 items
  assert(projection.isHeader(0));
  assert(projection.getItem(1)!.id == 't2'); // priority 1 before priority 2

  projection.dispose();
  controller.dispose();
}
```

## Recipes

<details>
<summary><strong>🌳 Item trees with ancestor-preserving filter &amp; tri-state selection</strong></summary>

```dart
import 'package:mz_collection/mz_collection.dart';

typedef Folder = ({String id, String? parentId, String name});

void runTreeExample() {
  final controller = CollectionController<Folder>(
    keyOf: (f) => f.id,
    parentKeyOf: (f) => f.parentId,
    initiallyExpanded: true,
  )..addAll([
    (id: 'root-a', parentId: null, name: 'Workspace'),
    (id: 'child-1', parentId: 'root-a', name: 'Design'),
    (id: 'child-2', parentId: 'root-a', name: 'Specs'),
  ]);

  final projection = CollectionProjection<Folder>(controller: controller);
  assert(projection.totalSlots == 3);

  controller.setExpanded('root-a', expanded: false);
  assert(projection.totalSlots == 1);

  controller.selectTree('root-a');
  assert(controller.treeSelectionStateOf('root-a') == SelectionState.all);

  projection.dispose();
  controller.dispose();
}
```

</details>

<details>
<summary><strong>🔍 Typed <code>ValueFilter</code>, <code>CellSearch</code> &amp; <code>HighlightRules</code></strong></summary>

```dart
import 'package:mz_collection/mz_collection.dart';

typedef Order = ({String id, String customer, int total});

void runQueryExample() {
  final controller = CollectionController<Order>(keyOf: (o) => o.id)
    ..addAll([
      (id: '1', customer: 'Acme Corp', total: 120),
      (id: '2', customer: 'Beta LLC', total: 950),
    ]);

  final search = CellSearch<Order>.collection(
    controller,
    textOf: (o, field) => field == 'customer' ? o.customer : '${o.total}',
  )..search('acme', fields: const ['customer']);
  assert(search.matches.length == 1);

  final highlights = HighlightRules<Order, String>.collection(
    controller,
    valueOf: (o, field) => o.total,
    rules: const [
      HighlightRule<String>(
        field: 'total',
        condition: HighlightCondition.aboveAverage(),
        style: 'high-value',
      ),
    ],
  );
  assert(highlights.rulesAt(controller['2']!, 'total').single.style == 'high-value');

  highlights.dispose();
  search.dispose();
  controller.dispose();
}
```

</details>

<details>
<summary><strong>📊 Formula-safe CSV / TSV / HTML / XLSX export</strong></summary>

```dart
import 'package:mz_collection/export.dart';

void runExportExample() {
  const grid = ExportGrid(
    header: ['Order', 'Amount'],
    rows: [
      [ExportCell('SO-100'), ExportCell('250', 250)],
      [ExportCell('=SUM(A1:A2)'), ExportCell('99', 99)],
    ],
    columnWidths: [120, 80],
  );

  final csv = grid.toCsv(); // escapes leading '=' against CSV injection
  final xlsxBytes = grid.toXlsx(); // valid .xlsx workbook bytes
  assert(csv.contains("'=SUM(A1:A2)"));
  assert(xlsxBytes.isNotEmpty);
}
```

</details>

<details>
<summary><strong>⚡ Reactive Streams &amp; Local DB (Drift, Firestore, Repository)</strong></summary>

```dart
import 'dart:async';
import 'package:mz_collection/mz_collection.dart';

typedef Todo = ({String id, String title, bool done});

Future<void> runStreamExample(Stream<List<Todo>> driftWatchStream) async {
  final controller = CollectionController<Todo>(keyOf: (t) => t.id);

  // 1. Snapshot stream (e.g. Drift `.watch()` or Firestore snapshots):
  //    re-binding with the same `id` automatically cancels the previous query.
  controller.bindStream(
    driftWatchStream,
    id: 'todos',
    diff: true,
    coalesce: const Duration(milliseconds: 8),
  );

  // 2. Action/delta stream (e.g. repository action stream or WebSocket):
  final repoActions = StreamController<CollectionStreamEvent<Todo>>();
  controller.bindEvents(
    repoActions.stream,
    coalesce: const Duration(milliseconds: 8),
  );

  repoActions.add(const CollectionStreamUpsert([(id: '1', title: 'Ship', done: false)]));
  await Future<void>.delayed(const Duration(milliseconds: 20));
  assert(controller.length == 1);

  // Automatically cancels all bound stream subscriptions & timers.
  controller.dispose();
  await repoActions.close();
}
```

</details>

<details>
<summary><strong>📄 Standalone generation-safe <code>Paginator</code></strong></summary>

```dart
import 'package:mz_collection/pagination.dart';

Future<void> runPaginationExample() async {
  final store = PageStore<String>();
  final paginator = Paginator<String>.manual(store: store);
  const request = BasicPaginationRequest(
    edge: PaginationEdge.trailing,
    token: PageToken.empty,
    limit: 20,
  );
  final gen = paginator.onStart(request);
  paginator.onComplete(
    request,
    const PageResponse(items: ['a', 'b'], nextToken: EndToken()),
    generation: gen,
  );
  assert(store.items.length == 2);
  paginator.dispose();
  store.dispose();
}
```

</details>

## Bundled AI Skills

`mz_collection` ships two [Dart `skills` CLI](https://pub.dev/packages/skills) bundles under `skills/` for AI coding agents:

| Skill | Covers |
| --- | --- |
| **`mz-collection-direct-collections`** | `CollectionController`, `CollectionProjection`, query managers, trees, `ValueFilter`, `CellSearch`, `HighlightRules`, `export.dart`, and `scheduling.dart` |
| **`mz-collection-pagination-requests`** | Standalone `Paginator`, `PageStore`, `PaginationState`, generation retirement, retries, and edge tokens |

```sh
dart pub global activate skills
dart pub global run skills get
```

## MZ Ecosystem

`mz_collection` is the L1 pure-Dart logic layer of the [MZ Packages](https://github.com/koiralapankaj7/mz) monorepo:

| Package | Role |
| --- | --- |
| [**mz_core**](https://pub.dev/packages/mz_core) | Pure-Dart notifications, event queues, disposal scopes, scheduling, memoization, undo history, and logging |
| [**mz_slivers**](https://pub.dev/packages/mz_slivers) | One lazy sliver for lists, grids, masonry, and nested pinned sections |
| [**mz_table**](https://pub.dev/packages/mz_table) | Virtualized enterprise data table (`MzTable` & `MzSliverTable`) |
| [**mz_lints**](https://pub.dev/packages/mz_lints) | Custom Dart lint rules for Flutter apps |

## License

MIT — see [LICENSE](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_collection/LICENSE).
