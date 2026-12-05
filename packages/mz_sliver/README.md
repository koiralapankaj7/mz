<div align="center">

# mz_sliver

**One lazy Flutter sliver for lists, grids, masonry, and custom layouts — with nested pinned headers & footers, painted section cards, and drag-and-drop reorder.**

[![pub package](https://img.shields.io/pub/v/mz_slivers.svg)](https://pub.dev/packages/mz_slivers)
[![CI](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml/badge.svg)](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml)
[![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_sliver)](https://codecov.io/gh/koiralapankaj7/mz)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)
![Zero Dependencies](https://img.shields.io/badge/dependencies-0%20third--party-brightgreen)

[Features](#features) • [Showcase](#showcase) • [Why mz_sliver?](#why-mz_sliver) • [Quick Start](#quick-start) • [Recipes](#recipes) • [API Overview](#api-overview) • [Example Gallery](#example-gallery) • [AI Skills](#bundled-ai-skills)

<br />

![mz_sliver live demo showing nested pinned sections, animated layout transitions, and drag reorder](doc/screenshots/playground_demo.webp)

</div>

---

`MzSliver` drops into any `CustomScrollView` and replaces separate list, grid, masonry, sticky-header, and reorderable slivers with a single virtualized engine. Built on pure `package:flutter/widgets.dart` (no Material or Cupertino imports) for Flutter 3.41.7+ / Dart 3.11.5+ with **zero third-party runtime dependencies**.

## Features

- **120 FPS virtualization up to 1M+ rows** — `O(visible)` layout, indexing, expand/collapse, and jumps with declared extents, lazy section builders, frame-budgeted mount pacing (`MzMountPacing`), element pooling (`MzSliverItemReuse`), and smooth extent easing (`MzExtentEasing`).
- **One sliver, any layout** — swap between `MzListLayout`, `MzGridLayout`, `MzMasonryLayout`, and custom `MzSliverLayout` subclasses without rebuilding mounted items, with automatic FLIP `layoutTransition` animations.
- **Multi-level pinned headers & footers** — arbitrarily nested pinned or scrolling headers and footers with tight-viewport overlap safety and zero per-frame overhead when unused.
- **Painted section cards & spacing** — `MzSectionDecoration` (rounded cards, borders on top, `followsPin`, `followsDrag`, zero-clip fast path) and `MzSectionSpacing` without extra wrapper widgets.
- **Built-in drag-and-drop reorder** — works across 1D lists, 2D grids, and reflowing masonry, with whole-section drags, multi-item sets (`MzIndexRange`), spring-loaded drop-into (`onDropIntoHover`), state-preserving `MzDragSourceMode.hidden`, keyboard moves, and screen-reader actions.
- **Pin-aware navigation & focus** — `revealIndex`, `ensureVisible`, `visibleRange`, `scrollAnchoring`, roving `tabStop`, and 4-axis `arrowKeyTraversal` across vertical, horizontal, RTL, and reversed scroll views.

## Showcase

| Nested Section Cards (Light) | Multi-Level Pinned Headers & Footers |
| :---: | :---: |
| ![Nested rounded section cards with multi-level pinned headers and pinned footers in Light theme](doc/screenshots/playground_cards.png) | ![Three-level nested pinned headers stacked at the top and pinned footers docked at the bottom](doc/screenshots/pinned_headers.png) |
| **Drag-and-Drop Reorder** | **Dark Staggered Masonry** |
| ![Mid-drag reorder with translucent ghost source, drop line indicator, and elevated overlay proxy](doc/screenshots/drag_reorder.png) | ![Dark theme four-column staggered masonry layout under a full-width pinned section header](doc/screenshots/masonry_dark.png) |

<div align="center">

**Horizontal, Reversed & RTL Dark Mode**

![Dark theme horizontal, reversed, right-to-left scrolling nested section cards with pinned headers](doc/screenshots/horizontal_rtl_dark.png)

</div>

## Why `mz_sliver`?

| Capability | `mz_sliver` | Flutter built-in slivers |
| --- | :---: | :---: |
| Lists, grids, masonry & custom layouts in one sliver | ✅ | Separate slivers (`SliverList`, `SliverGrid`, …) |
| Animated FLIP layout swap without remounting rows | ✅ | ❌ |
| Multi-level nested pinned headers **and** footers | ✅ | Single-level `SliverMainAxisGroup` only |
| Painted rounded section cards (`followsPin` / `followsDrag`) | ✅ | Manual wrapper / `DecoratedSliver` |
| Drag reorder across lists, grids, masonry & sections | ✅ | 1D `SliverReorderableList` only |
| Scroll anchoring for feeds & prepends | ✅ | Manual scroll-offset math |
| Pin-aware `revealIndex` & 4-axis keyboard traversal | ✅ | Leading-edge `ensureVisible` only |
| Pure `flutter/widgets.dart` (0 third-party deps) | ✅ | ✅ |

## Installation

```sh
flutter pub add mz_sliver
```

Or add it to your `pubspec.yaml`:

```yaml
dependencies:
  mz_sliver: ^0.1.0
```

## Quick Start

A scrollable list of orders under a pinned **"Open orders"** header:

```dart
import 'package:flutter/material.dart';
import 'package:mz_sliver/mz_sliver.dart';

/// Orders under one pinned "Open orders" header. [rowOf] gives each
/// order's row; make it once when the orders change, not in `build`.
Widget openOrders(List<String> orders, Map<String, int> rowOf) =>
    CustomScrollView(
      slivers: [
        MzSliver.builder(
          itemCount: orders.length + 1,
          itemKindBuilder: (index) => index == 0
              ? const MzSliverItemKind.header(level: 0)
              : MzSliverItemKind.item,
          // Each row's section start: the list reads the rows it shows,
          // not every row up front.
          itemSectionBuilder: (index) => index == 0 ? -1 : 0,
          itemExtent: 48,
          itemBuilder: (context, index) => index == 0
              ? const ColoredBox(
                  color: Colors.white,
                  child: Text('Open orders'),
                )
              : Text(orders[index - 1], key: ValueKey(orders[index - 1])),
          findChildIndexCallback: (key) =>
              key is ValueKey<String> ? rowOf[key.value] : null,
          // The same list: the same rows, so a rebuild reads only those
          // on screen.
          dataVersion: orders,
        ),
      ],
    );

/// The row of each order, under the header in row 0.
Map<String, int> rowsOf(List<String> orders) => {
  for (var i = 0; i < orders.length; i++) orders[i]: i + 1,
};
```

- **Row identity:** Like `ListView.builder`, each row is identified by its widget `Key`, and `findChildIndexCallback` keeps `State` attached when items move.
- **Fast rebuilds:** Passing the same `dataVersion` tells `MzSliver` that kinds and extents did not change, so rebuilds only touch on-screen rows; pass `revisionBuilder` to skip unchanged mounted rows too.
- **Declarative option:** For small static or grouped trees, use `MzSliver.list` with `MzSliverGroup`, `MzSliverHeader`, and `MzSliverFooter`.

## Recipes

<details>
<summary><strong>Declarative grouped sections with pinned header & footer</strong></summary>

```dart
CustomScrollView(
  slivers: [
    MzSliver.list(
      children: [
        MzSliverGroup(
          header: const MzSliverHeader(child: Text('Engineering')),
          footer: const MzSliverFooter(child: Text('2 members')),
          children: const [
            Text('Alice'),
            Text('Bob'),
          ],
        ),
      ],
    ),
  ],
)
```

</details>

<details>
<summary><strong>Animated FLIP layout swap (List ↔ Grid ↔ Masonry)</strong></summary>

```dart
MzSliver.builder(
  itemCount: items.length,
  layout: switch (mode) {
    ViewMode.list => const MzListLayout(spacing: 8),
    ViewMode.grid => MzGridLayout.count(
      crossAxisCount: 3,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
    ),
    ViewMode.masonry => MzMasonryLayout.count(
      crossAxisCount: 3,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
    ),
  },
  layoutTransition: const AnimationStyle(
    duration: Duration(milliseconds: 250),
    curve: Curves.easeOutCubic,
  ),
  itemBuilder: (context, index) => ItemCard(
    key: ValueKey(items[index].id),
    item: items[index],
  ),
)
```

</details>

<details>
<summary><strong>Drag-and-drop reorder</strong></summary>

```dart
MzSliver.builder(
  itemCount: items.length,
  reorder: MzReorderConfig(
    onReorder: (drop) => setState(() {
      final moved = [for (final i in drop.indices) items[i]];
      for (final i in drop.indices.reversed) {
        items.removeAt(i);
      }
      items.insertAll(drop.toIndex, moved);
    }),
  ),
  itemBuilder: (context, index) => ListTile(
    key: ValueKey(items[index].id),
    title: Text(items[index].title),
    trailing: const MzDragHandle(child: Icon(Icons.drag_handle)),
  ),
)
```

</details>

<details>
<summary><strong>Painted section cards & spacing</strong></summary>

```dart
MzSliver.builder(
  itemCount: rows.length,
  itemKindBuilder: (i) => rows[i].kind,
  itemSectionBuilder: (i) => rows[i].sectionStart,
  sectionDecoration: MzSectionDecoration(
    decoration: BoxDecoration(
      color: const Color(0xFFF5F5F5),
      borderRadius: BorderRadius.circular(12),
    ),
    margin: const EdgeInsets.symmetric(horizontal: 12),
    followsPin: true,
  ),
  sectionSpacing: const MzSectionSpacing(afterHeader: 8, after: 16),
  itemBuilder: (context, index) => RowTile(rows[index]),
)
```

</details>

## API Overview

| Area | Key Types |
| --- | --- |
| **Sliver & Delegation** | `MzSliver`, `MzSliver.builder`, `MzSliver.list`, `MzSliverState`, `MzSliverChildBuilderDelegate`, `MzSliverChildListDelegate`, `MzSliverIndex`, `MzSliverItemKind` |
| **Layouts** | `MzListLayout`, `MzGridLayout`, `MzMasonryLayout`, `MzSliverLayout`, `MzItemLayoutSink`, `MzSliverPaintContext`, `MzSliverDivider` |
| **Pinning & Sections** | `MzSliverPinning`, `MzPinRelease`, `MzSliverGroup`, `MzSliverHeader`, `MzSliverFooter`, `MzSectionDecoration`, `MzSectionSpacing`, `MzSectionBackground` |
| **Drag Reorder** | `MzReorderConfig`, `MzReorderDrop`, `MzDragHandle`, `MzProxyDecorators`, `MzDropIndicator`, `MzIndexRange`, `MzDragSourceMode` |
| **Navigation, Focus & Perf** | `MzSliverFocus`, `MzMountPacing`, `MzSliverItemReuse`, `MzExtentEasing`, `revealIndex`, `ensureVisible`, `scrollAnchoring` |

For deep dives and recipes (grouped lists, trees, tables, feeds, and custom layouts), see [`doc/guide.md`](doc/guide.md) and [`doc/custom_layout.md`](doc/custom_layout.md).

## Example Gallery

`example/` is a complete interactive gallery with one page per feature, live controls, light/dark toggle, LTR/RTL toggle, text scaling, and 100k-row stress tests:

```sh
cd example && flutter run -d chrome
```

| Category | Pages |
| --- | --- |
| **Basics** | Playground, List layout, Row API |
| **Layouts** | Grid, Masonry, Custom layout, Layout swap & FLIP transition |
| **Sections & Cards** | Pinned headers & footers, Sibling slivers, Dividers, Section backgrounds |
| **Data & Index** | Indexed data & revisions, Index edits & compile, Tree |
| **Reorder** | List reorder, Grid & masonry reorder |
| **Navigation & Focus** | Reveal & scroll to item, Focus traversal, Feed & scroll anchoring |
| **Performance & Platform** | Heavy rows & mount pacing, 100k rows, Keep-alive, RTL, Accessibility, Theming |

See [`example/FEATURES.md`](example/FEATURES.md) for the full feature-to-page map.

## Bundled AI Skills

`mz_sliver` ships two [Dart `skills` CLI](https://pub.dev/packages/skills) bundles under `skills/` for AI coding agents:

- **`mz-sliver-lazy-layouts`** — layouts, pinning, section cards, drag reorder, 120 FPS scaling, focus, and all 67 public exports.
- **`mz-sliver-custom-layouts`** — authoring custom `MzSliverLayout` subclasses (invariants, RTL/axis resolution, reorder preview, custom painting, and testing).

```sh
dart pub global activate skills
dart pub global run skills get
```

## MZ Ecosystem

`mz_sliver` is part of the [MZ Packages](https://github.com/koiralapankaj7/mz) monorepo:

- [**mz_core**](https://pub.dev/packages/mz_core) — Pure-Dart notifications, event queues, disposal scopes, scheduling, memoization, undo history, and logging.
- [**mz_collection**](https://pub.dev/packages/mz_collection) — Pure-Dart collection state management (filter, sort, group, tree, selection, pagination).
- [**mz_table**](https://pub.dev/packages/mz_table) — Virtualized enterprise data table (`MzTable` & `MzSliverTable`) powered by `mz_sliver`.
- [**mz_lints**](https://pub.dev/packages/mz_lints) — Custom Dart lint rules for Flutter apps.

## License

MIT — see [LICENSE](LICENSE).
