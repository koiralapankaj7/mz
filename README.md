<div align="center">

# MZ Packages

**High-performance, modular Dart & Flutter packages — from pure-Dart foundations and collection state to 120 FPS virtualized slivers and enterprise data tables.**

[![CI](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml/badge.svg)](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![Flutter & Dart](https://img.shields.io/badge/Flutter%20%26%20Dart-120%20FPS%20Ready-02569B?logo=flutter&logoColor=white)

[Packages](#packages) • [Showcase](#showcase) • [Architecture](#architecture) • [Quick Start](#quick-start) • [Development](#development) • [Contributing](#contributing)

</div>

---

## Showcase

| `mz_table` — Enterprise Data Table | `mz_slivers` — One Lazy Sliver for Every Layout |
| :---: | :---: |
| ![mz_table live demo](packages/mz_table/doc/screenshots/playground_demo.webp)<br /><sub>100k+ rows, 365+ cols, pinned bands, inline editing &amp; range selection</sub> | ![mz_slivers live demo](packages/mz_slivers/doc/screenshots/playground_demo.webp)<br /><sub>Lists, grids, masonry, nested pinned sections &amp; drag reorder</sub> |

## Packages

| Package | Pub | Coverage | Layer | Description |
| --- | :---: | :---: | :---: | --- |
| [**mz_core**](packages/mz_core/) | [![pub](https://img.shields.io/pub/v/mz_core.svg)](https://pub.dev/packages/mz_core) | [![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_core)](https://codecov.io/gh/koiralapankaj7/mz) | Pure Dart | Notifications, event queues, disposal scopes, scheduling, memoization, undo history, and structured logging |
| [**mz_collection**](packages/mz_collection/) | [![pub](https://img.shields.io/pub/v/mz_collection.svg)](https://pub.dev/packages/mz_collection) | [![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_collection)](https://codecov.io/gh/koiralapankaj7/mz) | Pure Dart | Collection state management with filtering, sorting, grouping, trees, selection, pagination, and aggregation |
| [**mz_slivers**](packages/mz_slivers/) | [![pub](https://img.shields.io/pub/v/mz_slivers.svg)](https://pub.dev/packages/mz_slivers) | [![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_slivers)](https://codecov.io/gh/koiralapankaj7/mz) | Flutter | One lazy sliver for lists, grids, masonry & custom layouts with nested pinned headers/footers and drag reorder |
| [**mz_table**](packages/mz_table/) | [![pub](https://img.shields.io/pub/v/mz_table.svg)](https://pub.dev/packages/mz_table) | [![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_table)](https://codecov.io/gh/koiralapankaj7/mz) | Flutter | Virtualized enterprise data table (`MzTable` & `MzSliverTable`) with pinning, editing, range selection & export |
| [**mz_hierarchy**](packages/mz_hierarchy/) | [![pub](https://img.shields.io/pub/v/mz_hierarchy.svg)](https://pub.dev/packages/mz_hierarchy) | [![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_hierarchy)](https://codecov.io/gh/koiralapankaj7/mz) | Flutter | 120 FPS virtualized 2D org chart & hierarchy renderer (`MzHierarchyView`) with Buchheim-Walker layout, pan/zoom & canvas connectors |
| [**mz_lints**](packages/mz_lints/) | [![pub](https://img.shields.io/pub/v/mz_lints.svg)](https://pub.dev/packages/mz_lints) | - | Analyzer | Custom Dart lint rules and IDE quick fixes for Flutter apps |

## Architecture

Each package owns a single concern with strict downward-only dependencies — render packages stay data-agnostic and never import data/collection engines:

```text
L2  Flutter Renderers     mz_table      (MzTable, MzSliverTable, columns, editing, selection)
                          mz_hierarchy  (MzHierarchyView, Buchheim-Walker 2D layout, pan/zoom, connectors)
                             │
                          mz_slivers    (1D lazy sliver, nested pinned sections, list/grid/masonry, reorder)

L1  Pure-Dart Logic       mz_collection (sort, filter, group, tree, selection, pagination, aggregation)

L0  Pure-Dart Foundation  mz_core       (Controller, DisposalScope, EventManager, Debouncer, Memoizer, Logger)

Dev Tooling               mz_lints      (Dart analyzer plugin & quick fixes)
```

## Quick Start

<details open>
<summary><strong>🔔 mz_core — Pure-Dart state, events &amp; disposal</strong></summary>

```yaml
dependencies:
  mz_core: ^3.0.0
```

```dart
import 'package:mz_core/mz_core.dart';

final scope = DisposalScope();
final counter = ValueController<int>(0);
scope
  ..add(counter.dispose)
  ..add(counter.addValueListener((v) => print('Count: $v')));

counter.value = 42;
scope.disposeSync();
```

</details>

<details>
<summary><strong>🧩 mz_slivers — One lazy sliver for lists, grids &amp; masonry</strong></summary>

```yaml
dependencies:
  mz_slivers: ^0.3.0
```

```dart
import 'package:mz_slivers/mz_slivers.dart';

final list = CustomScrollView(
  slivers: [
    MzSliver.builder(
      itemCount: items.length,
      layout: const MzListLayout(spacing: 8),
      itemBuilder: (context, index) => ItemRow(items[index]),
    ),
  ],
);
```

</details>

<details>
<summary><strong>📊 mz_table — Virtualized enterprise data table</strong></summary>

```yaml
dependencies:
  mz_table: ^0.4.0
```

```dart
import 'package:mz_table/mz_table.dart';

final table = MzTable.builder(
  rowCount: people.length,
  rowKey: (row) => people[row].id,
  columns: [
    MzColumn(id: 'name', title: 'Name', text: (row) => people[row].name),
    MzColumn(id: 'age', title: 'Age', text: (row) => '${people[row].age}'),
  ],
);
```

</details>

<details>
<summary><strong>🗂️ mz_collection — Pure-Dart collection state</strong></summary>

```yaml
dependencies:
  mz_collection: ^0.2.0
```

```dart
import 'package:mz_collection/mz_collection.dart';

final controller = CollectionController<Task>(
  keyOf: (task) => task.id,
)..addAll(tasks);
```

</details>

<details>
<summary><strong>🌳 mz_hierarchy — Virtualized 2D org chart &amp; hierarchy view</strong></summary>

```yaml
dependencies:
  mz_hierarchy: ^0.2.0
```

<!-- not checked: mz_hierarchy is not released with the others -->
```dart
import 'package:flutter/widgets.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

MzHierarchyView<Employee>(
  items: employees,
  keyOf: (e) => e.id,
  parentKeyOf: (e) => e.managerId,
  orientation: MzHierarchyOrientation.compact,
  nodeBuilder: (context, employee, info) => Center(child: Text(employee.name)),
)
```

</details>

<details>
<summary><strong>🛠️ mz_lints — Custom Dart analyzer plugin</strong></summary>

```yaml
# pubspec.yaml
dev_dependencies:
  mz_lints: ^0.2.0
```

```yaml
# analysis_options.yaml
plugins:
  mz_lints: ^0.2.0
```

</details>

## Development

Each package under `packages/` manages its own SDK constraint and dependencies independently.

```sh
# Analyze a package
cd packages/mz_table && flutter pub get && flutter analyze --fatal-infos

# Run tests (excluding platform goldens and timing benchmarks)
flutter test -x "golden || perf"

# Run pure-Dart package tests (e.g. mz_core)
cd packages/mz_core && dart pub get && dart test
```

## Contributing

Contributions are welcome! Please read our [Contributing Guide](CONTRIBUTING.md) and [Release Guidelines](RELEASE.md) before submitting a pull request.

## License

MIT — see [LICENSE](LICENSE).
