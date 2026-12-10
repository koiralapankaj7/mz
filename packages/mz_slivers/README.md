<div align="center">

# mz_slivers

**One lazy Flutter sliver for lists, grids, masonry, and custom layouts — with nested pinned headers & footers, painted section cards, and drag-and-drop reorder.**

[![pub package](https://img.shields.io/pub/v/mz_slivers.svg)](https://pub.dev/packages/mz_slivers)
[![CI](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml/badge.svg)](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml)
[![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_slivers)](https://codecov.io/gh/koiralapankaj7/mz)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)

![Pure widgets.dart](https://img.shields.io/badge/pure-widgets.dart-02569B?logo=flutter&logoColor=white)
![Zero Dependencies](https://img.shields.io/badge/dependencies-0%20third--party-brightgreen)
![120 FPS Web](https://img.shields.io/badge/web%20CanvasKit-120%20FPS-blueviolet)
![1M+ Rows](https://img.shields.io/badge/scale-1M%2B%20rows-orange)

[Features](#features) • [Showcase](#showcase) • [Why mz_slivers?](#why-mz_slivers) • [Quick Start](#quick-start) • [Recipes](#recipes) • [API Overview](#api-overview) • [Example Gallery](#example-gallery) • [AI Skills](#bundled-ai-skills)

<br />

![mz_slivers live demo showing nested pinned sections, animated layout transitions, and drag reorder](doc/screenshots/playground_demo.webp)
<br />
<sub>Nested pinned sections, animated List ↔ Grid ↔ Masonry FLIP transitions, and drag-and-drop reorder — all from a single <code>MzSliver</code>.</sub>

</div>

---

> **`MzSliver`** drops into any `CustomScrollView` and replaces separate list, grid, masonry, sticky-header, and reorderable slivers with one virtualized engine. Built on pure `package:flutter/widgets.dart` (no Material or Cupertino imports) for **Flutter 3.41.7+ / Dart 3.11.5+**.

## Platform Support

| Android | iOS | Web | macOS | Windows | Linux |
| :---: | :---: | :---: | :---: | :---: | :---: |
| ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>⚡ 120 FPS Virtualization (1M+ Rows)</strong><br />
      <code>O(visible)</code> layout, indexing, expand/collapse, and jumps with declared extents, lazy section builders, frame-budgeted mount pacing (<code>MzMountPacing</code>), element pooling (<code>MzSliverItemReuse</code>), and extent easing (<code>MzExtentEasing</code>).
    </td>
    <td width="50%" valign="top">
      <strong>🧩 One Sliver, Any Layout</strong><br />
      Swap freely between <code>MzListLayout</code>, <code>MzGridLayout</code>, <code>MzMasonryLayout</code>, and custom <code>MzSliverLayout</code> subclasses without remounting rows — with automatic FLIP <code>layoutTransition</code> animations.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>📌 Multi-Level Pinned Headers &amp; Footers</strong><br />
      Arbitrarily nested pinned or scrolling headers and footers with tight-viewport overlap safety and zero per-frame overhead when unused.
    </td>
    <td width="50%" valign="top">
      <strong>🎨 Painted Section Cards &amp; Spacing</strong><br />
      <code>MzSectionDecoration</code> (rounded cards, borders on top, <code>followsPin</code>, <code>followsDrag</code>, zero-clip fast path) and <code>MzSectionSpacing</code> with no wrapper widgets per section.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>✋ Built-In Drag-and-Drop Reorder</strong><br />
      Works across 1D lists, 2D grids, and reflowing masonry — with whole-section drags, multi-item sets (<code>MzIndexRange</code>), spring-loaded drop-into (<code>onDropIntoHover</code>), state-preserving <code>hidden</code> mode, keyboard moves, and screen-reader actions.
    </td>
    <td width="50%" valign="top">
      <strong>🧭 Pin-Aware Navigation &amp; Focus</strong><br />
      <code>revealIndex</code>, <code>ensureVisible</code>, <code>visibleRange</code>, <code>scrollAnchoring</code>, roving <kbd>Tab</kbd> stops, and 4-axis <kbd>↑</kbd> <kbd>↓</kbd> <kbd>←</kbd> <kbd>→</kbd> traversal across vertical, horizontal, RTL, and reversed scroll views.
    </td>
  </tr>
  <tr>
    <td colspan="2" valign="top">
      <strong>🌿 Zero-Widget Tree &amp; Thread Guides</strong><br />
      Paint-only <code>MzTreeGuides</code> (<code>.solid</code>, <code>.dashed</code>, <code>.rounded</code>, clickable <code>.rail</code>, avatar-center <code>.thread</code> across spacing gaps, or custom <code>MzTreeGuidePainter</code>) with gradient shaders, O(1) gutter hit-testing (<code>onGuideTap</code> / <code>onGuideHover</code>), <code>repaint</code> hooks, and bidirectional branch glow animations at 120 FPS with zero extra widgets.
    </td>
  </tr>
</table>

## Showcase

| Nested Section Cards (Light) | Multi-Level Pinned Headers & Footers |
| :---: | :---: |
| ![Nested rounded section cards with multi-level pinned headers and pinned footers in Light theme](doc/screenshots/playground_cards.png)<br /><sub>Rounded section cards painted directly by the sliver</sub> | ![Three-level nested pinned headers stacked at the top and pinned footers docked at the bottom](doc/screenshots/pinned_headers.png)<br /><sub>3-level stacked pinned headers + docked pinned footers</sub> |
| **Drag-and-Drop Reorder** | **Dark Staggered Masonry** |
| ![Mid-drag reorder with translucent ghost source, drop line indicator, and elevated overlay proxy](doc/screenshots/drag_reorder.png)<br /><sub>Ghost source, drop indicator, and elevated overlay proxy</sub> | ![Dark theme four-column staggered masonry layout under a full-width pinned section header](doc/screenshots/masonry_dark.png)<br /><sub>4-column staggered masonry under a full-width pinned header</sub> |

<div align="center">

**Horizontal, Reversed & RTL Dark Mode**

![Dark theme horizontal, reversed, right-to-left scrolling nested section cards with pinned headers](doc/screenshots/horizontal_rtl_dark.png)
<br />
<sub>Horizontal, reversed, and right-to-left scrolling with nested pinned section cards</sub>

</div>

## Why `mz_slivers`?

| Capability | `mz_slivers` | Flutter Built-In Slivers |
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
flutter pub add mz_slivers
```

Or add it to your `pubspec.yaml`:

```yaml
dependencies:
  mz_slivers: ^0.2.0
```

## Quick Start

A scrollable list of orders under a pinned **"Open orders"** header:

```dart
import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart';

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

> **How it stays fast:**
> - **Identity:** Rows are keyed just like `ListView.builder`; `findChildIndexCallback` keeps `State` attached when items move.
> - **Rebuilds:** Holding the same `dataVersion` skips re-reading kinds and extents on rebuilds; add `revisionBuilder` to skip unchanged mounted rows too.
> - **Static / small groups:** Prefer declarative children? Use `MzSliver.list` with `MzSliverGroup`, `MzSliverHeader`, and `MzSliverFooter`.

## Recipes

<details>
<summary><strong>📂 Declarative grouped sections with pinned header &amp; footer</strong></summary>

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
<summary><strong>🔀 Animated FLIP layout swap (List ↔ Grid ↔ Masonry)</strong></summary>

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
<summary><strong>✋ Drag-and-drop reorder</strong></summary>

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
<summary><strong>🎨 Painted section cards &amp; spacing</strong></summary>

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
| **Tree & Thread Guides** | `MzTreeGuides`, `MzTreeItemInfo`, `MzTreeGuideStyle`, `MzTreeGuideHighlight`, `MzTreeGlowDirection`, `MzTreeGuidePaintOrder`, `MzTreeGuideDetails`, `MzTreeGuidePainter` |
| **Drag Reorder** | `MzReorderConfig`, `MzReorderDrop`, `MzDragHandle`, `MzProxyDecorators`, `MzDropIndicator`, `MzIndexRange`, `MzDragSourceMode` |
| **Navigation, Focus & Perf** | `MzSliverFocus`, `MzMountPacing`, `MzSliverItemReuse`, `MzExtentEasing`, `revealIndex`, `ensureVisible`, `scrollAnchoring` |

> **Deep dives:** Read [`doc/guide.md`](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_slivers/doc/guide.md) for grouped lists, trees, tables, and feeds, or [`doc/custom_layout.md`](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_slivers/doc/custom_layout.md) for authoring custom `MzSliverLayout` subclasses.

## Example Gallery

`example/` is an interactive gallery with one page per feature, live controls, light/dark & LTR/RTL toggles, text scaling, and 100k-row stress tests:

```sh
cd example && flutter run -d chrome
```

| Category | Pages |
| --- | --- |
| **Basics** | Playground, List layout, Row API |
| **Layouts** | Grid, Masonry, Custom layout, Layout swap & FLIP transition |
| **Sections & Cards** | Pinned headers & footers, Sibling slivers, Dividers, Section backgrounds |
| **Data & Index** | Indexed data & revisions, Index edits & compile, Tree, Tree & thread guides |
| **Reorder** | List reorder, Grid & masonry reorder |
| **Navigation & Focus** | Reveal & scroll to item, Focus traversal, Feed & scroll anchoring |
| **Performance & Platform** | Heavy rows & mount pacing, 100k rows, Keep-alive, RTL, Accessibility, Theming |

See [`example/FEATURES.md`](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_slivers/example/FEATURES.md) for the full feature-to-page map.

## Bundled AI Skills

`mz_slivers` ships two [Dart `skills` CLI](https://pub.dev/packages/skills) bundles under `skills/` for AI coding agents:

| Skill | Covers |
| --- | --- |
| **`mz-sliver-lazy-layouts`** | Layouts, pinning, section cards, tree/thread guides, drag reorder, 120 FPS scaling, focus, and all 78 public exports |
| **`mz-sliver-custom-layouts`** | Authoring custom `MzSliverLayout` subclasses (invariants, RTL/axis resolution, reorder preview, painting, testing) |

```sh
dart pub global activate skills
dart pub global run skills get
```

## MZ Ecosystem

`mz_slivers` is part of the [MZ Packages](https://github.com/koiralapankaj7/mz) monorepo:

| Package | Role |
| --- | --- |
| [**mz_core**](https://pub.dev/packages/mz_core) | Pure-Dart notifications, event queues, disposal scopes, scheduling, memoization, undo history, and logging |
| [**mz_collection**](https://pub.dev/packages/mz_collection) | Pure-Dart collection state management (filter, sort, group, tree, selection, pagination) |
| [**mz_table**](https://pub.dev/packages/mz_table) | Virtualized enterprise data table (`MzTable` & `MzSliverTable`) powered by `mz_slivers` |
| [**mz_lints**](https://pub.dev/packages/mz_lints) | Custom Dart lint rules for Flutter apps |

## License

MIT — see [LICENSE](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_slivers/LICENSE).
