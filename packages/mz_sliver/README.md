# mz_sliver

[![pub package](https://img.shields.io/pub/v/mz_slivers.svg)](https://pub.dev/packages/mz_slivers)
[![CI](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml/badge.svg)](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml)
[![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_sliver)](https://codecov.io/gh/koiralapankaj7/mz)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)

![mz_sliver live demo showing nested pinned sections, animated layout transitions, and drag reorder](doc/screenshots/playground_demo.webp)

`MzSliver` is a single virtualized Flutter sliver for lists, grids, masonry,
and custom layouts with multi-level pinned headers and footers, painted section
cards, drag-and-drop reordering, scroll anchoring, and pin-aware focus
traversal. Built on pure `package:flutter/widgets.dart` (no Material or
Cupertino imports) for Flutter 3.41.7+ / Dart 3.11.5+ with **zero third-party
runtime dependencies**.

## Highlights

- **120 FPS virtualization up to 1M+ rows**: O(visible) layout, indexing,
  expand/collapse, and jumps with declared extents, lazy section builders,
  optional frame-budgeted mount pacing (`MzMountPacing`), element pooling
  (`MzSliverItemReuse`), and smooth extent easing (`MzExtentEasing`).
- **One sliver, any layout**: swap freely between `MzListLayout`,
  `MzGridLayout`, `MzMasonryLayout`, and custom `MzSliverLayout` subclasses
  without rebuilding mounted items — with automatic FLIP `layoutTransition`
  animations.
- **Multi-level pinned headers & footers**: arbitrarily nested pinned or loose
  headers and footers (`MzSliverItemKind` or `MzSliverGroup` / `MzSliverHeader`
  / `MzSliverFooter`) with tight-viewport overlap safety and zero per-frame
  cost when unused.
- **Painted section cards & spacing**: `MzSectionDecoration` (rounded cards,
  borders on top, `followsPin`, `followsDrag`, zero-clip fast path) and
  `MzSectionSpacing` with no extra wrapper widgets per section.
- **Built-in drag-and-drop reorder**: 1D lists, 2D grids, reflowing masonry,
  whole-section drags, multi-item drag sets (`MzIndexRange`), tree drop-into
  with spring-loaded hover expand (`onDropIntoHover`), state-preserving
  `MzDragSourceMode.hidden`, keyboard moves, and screen-reader actions.
- **Pin-aware navigation & focus**: `revealIndex`, `ensureVisible`,
  `visibleRange`, `scrollAnchoring`, roving `tabStop`, and 4-axis
  `arrowKeyTraversal` (including vertical, horizontal, RTL, and reverse).

## Installation

```sh
flutter pub add mz_sliver
```

## Quick start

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

As with `ListView.builder`, a row's identity is the key of the widget its
builder returns; `findChildIndexCallback` tells the list where a key went, so
a row that moves keeps its state. A `setState` above the list rebuilds only
the rows on screen when it passes the same `dataVersion` (here the orders
list): the list keeps the kinds and extents it read. Without a `dataVersion`
every new delegate is read again, so the list is right by default; a held
version is the promise that the kinds and extents did not change, and debug
builds report a change on screen that it hid. A new delegate rebuilds the
mounted rows unless `revisionBuilder` says they are unchanged.
`test/readme_quick_start_test.dart` compiles and runs this snippet.

## API overview

- **Rows**: `MzSliver.builder` (`itemCount`, `itemBuilder`,
  `itemKindBuilder`, `itemExtent` or `itemExtentBuilder`,
  `itemSectionBuilder`, `itemSectionEndBuilder`, `findChildIndexCallback`,
  `revisionBuilder`, `dataVersion`), like `ListView.builder`;
  `MzSliver.list(children:)`, like `ListView(children:)`, where
  `MzSliverGroup` (a header, rows, nested groups and an optional footer),
  `MzSliverHeader` and `MzSliverFooter` make groups; or
  `MzSliver(delegate:)` with any `MzSliverChildDelegate`
  (`MzSliverChildBuilderDelegate` or a custom subclass). `MzSliverItemKind`
  gives a row its role and group level (`item`, `itemAt(level)`,
  `header(level:, pinned:)`, `footer(level:, pinned:)`). With
  `itemSectionBuilder` (and `itemSectionEndBuilder` for pinned footers) the
  list reads only the rows it shows instead of scanning every item up front.
- **Layout**: `MzListLayout` (spacing, padding, painted `divider`, optional
  `itemExtent`, estimates for rows that measure), `MzGridLayout` (any
  `SliverGridDelegate`, plus `.count` and `.extent`), `MzMasonryLayout`
  (staggered columns via `MzMasonryGridDelegate`, plus `.count` and `.extent`),
  or a custom `MzSliverLayout`. Layout swaps do not rebuild mounted children.
- **Widget & state**: `MzSliver(delegate:, layout:, reorder:, ...)` with
  `scrollAnchoring`, `sectionDecoration`, `sectionSpacing`, `pacing`
  (`MzMountPacing`), `itemReuse` (`MzSliverItemReuse`), `skeleton`
  (`MzSliverSkeleton`), `pinning` (`MzSliverPinning`), `focus`
  (`MzSliverFocus`), `extentEasing` (`MzExtentEasing`), and `layoutTransition`
  (`AnimationStyle`). Reach `MzSliverState` with a `GlobalKey<MzSliverState>`
  or `MzSliver.of(context)` to call `revealIndex`, `ensureVisible`,
  `visibleRange`, `moveItem`, `moveSection`, or `cancelReorder`.
- **Reorder**: `MzReorderConfig` (`onReorder(MzReorderDrop)`, `onReorderStart`,
  `onReorderUpdate`, `onReorderEnd`, `canDrag`, `canDropTo`, `canMoveTo`,
  `rangeOf`, `dragSetOf`, `allowDropInto` + `onDropIntoHover`, `dropIndicator`,
  `sectionDropIndicator`, `proxyDecorator` via `MzProxyDecorators`,
  `dragSourceMode`, `motion` via `MzReorderMotion`), `MzDragHandle`,
  `MzDragHandle.longPress`, `MzOverlayDragHandle`, and
  `MzReorderableItemInfo`. Indices are structural (counting headers and
  footers); the caller owns the domain mutation.

The full guide, with recipes for grouped lists, trees, tables and feeds, is
[`doc/guide.md`](doc/guide.md); custom layouts are covered in
[`doc/custom_layout.md`](doc/custom_layout.md).

## Bundled AI skills

`mz_sliver` ships two [Dart `skills` CLI](https://pub.dev/packages/skills)
bundles under `skills/` for AI coding agents:

- **`mz-sliver-lazy-layouts`** — complete guide to `MzSliver` layouts,
  pinning, section cards, drag reorder, 120 FPS scaling, focus, and all 67
  public exports.
- **`mz-sliver-custom-layouts`** — dedicated guide for authoring custom
  `MzSliverLayout` subclasses (invariants, RTL/axis/padding resolution,
  `applyExtentChanges`, `layoutReorderPreview`, custom `paint`, and testing).

Install them into your project with:

```sh
dart pub global activate skills
dart pub global run skills get
```

## Example gallery

`example/` is an interactive gallery with one page per feature: the live
sliver, a control panel for its options and what to try. The toolbar switches
light / dark, LTR / RTL, text scale and the sample size.

```sh
cd example && flutter run -d chrome
```

| Area | Pages |
| --- | --- |
| Basics | Playground, List layout, Row API |
| Layouts | Grid, Masonry, Custom layout, Layout swap & transition |
| Decoration | Dividers, Section backgrounds |
| Sections & pinning | Pinned headers & footers, Sibling slivers |
| Data & index | Indexed data & revisions, Index edits & compile, Tree |
| Navigation & focus | Reveal & scroll to item, Focus traversal, Feed & scroll anchoring |
| Reorder | Reorder: list, Reorder: grid & masonry |
| Performance | Heavy rows & mount pacing, Large data (100k) |
| State | Keep-alive & row state |
| Platform | Right-to-left, Accessibility, Theming |
| Labs | Pinned section lab |

[`example/FEATURES.md`](example/FEATURES.md) maps every public feature to its
page.

## Tests

```sh
flutter test -x "golden || perf"   # behaviour
flutter test -t golden             # golden images (platform-dependent)
flutter test -t perf               # timing diagnostics
(cd example && flutter test)
flutter analyze
```

Tests tagged `perf` (`test/perf/`, `*_benchmark_test.dart`) report timings
and are diagnostics, not frame-budget acceptance; `golden` tests compare
against images rendered on one platform. Both tags are declared in
`dart_test.yaml`. Where the engine came from is recorded in
[`SOURCE.md`](SOURCE.md).
