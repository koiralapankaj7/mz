# Multi-Level Pinning, Sections, Decorations & Spacing

## Nested Groups via `MzSliverItemKind`

Sections are inferred from flat item order and nesting `level` (`0`, `1`, `2`, …):

| Kind | Meaning |
|---|---|
| `MzSliverItemKind.item` | Plain item belonging to the nearest open group (or top-level if none). |
| `MzSliverItemKind.itemAt(int level)` | Plain item explicitly attached to an outer depth `level` (closes deeper open groups). |
| `MzSliverItemKind.header(level: L, pinned: true)` | Opens a section at depth `L`; sticks to leading edge while section is in view (`pinned: false` opens a scrolling/loose section without pinning). |
| `MzSliverItemKind.footer(level: L, pinned: true)` | Closes the open section at depth `L`; sticks to trailing edge while section is in view (`pinned: false` scrolls with its rows while still closing the section). |

Lists without headers or footers pay zero per-frame pinning cost.

### Static Grouped Lists (`MzSliver.list`)

For small widget trees, compose `MzSliverGroup`, `MzSliverHeader`, and
`MzSliverFooter` directly (nesting `MzSliverGroup` arbitrarily deep):

```dart
import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart';

Widget buildStaticGroups() => CustomScrollView(
  slivers: [
    MzSliver.list(
      children: [
        MzSliverGroup(
          header: const MzSliverHeader(child: Text('Americas')),
          footer: const MzSliverFooter(child: Text('End of Americas')),
          children: [
            MzSliverGroup(
              header: const MzSliverHeader(child: Text('Canada')),
              children: const [Text('Toronto'), Text('Vancouver')],
            ),
          ],
        ),
      ],
    ),
  ],
);
```

## Pinning Behaviour (`MzSliverPinning`)

```dart
import 'package:mz_slivers/mz_slivers.dart';

const pinning = MzSliverPinning(
  release: MzPinRelease.atEnd, // or MzPinRelease.slide
  clipRows: true,              // default: true
);
```

- **`release`**:
  - `MzPinRelease.atEnd` (default): pinned headers hold until the sliver's
    content finishes scrolling out.
  - `MzPinRelease.slide`: pinned headers slide out into a following sibling
    sliver proportionally to remaining visible space.
- **`clipRows`** (default `true`): clips scrolling rows (and hit-testing) at
  the inner edges of held pinned headers and footers so items never bleed behind
  transparent, rounded, or margined pinned bars. Set `false` only for
  frosted-glass / translucent headers meant to reveal content behind them.
- **Tight-viewport safety**: pinned rows always leave some of the viewport for
  the others, if only a pixel. A header or footer that would take the last of it
  scrolls with its rows, and so do the deeper ones; footers yield to headers, so
  the two never overlap.

## Section Decorations (`MzSectionDecoration`) & Spacing (`MzSectionSpacing`)

Both support a static value (all sections) or `.builder((MzSectionInfo s) => ...)`
resolved lazily per visible section:

- **`MzSectionInfo`** fields: `headerIndex`, `depth`, `itemCount`, `isInnermost`.
- **`MzSectionDecoration`** parameters:
  - `decoration` (`Decoration`, e.g. `BoxDecoration`, `ShapeDecoration`) — required.
  - `margin` (`EdgeInsetsGeometry`, default `EdgeInsets.zero`) — inset from the
    sliver's cross-axis edges (`0` stays flush; negative values extend outward).
  - `includeHeader` (default `true`) / `includeFooter` (default `true`) —
    whether the card covers the section's header/footer.
  - `followsPin` (default `false`) — keeps borders and rounded corners pinned
    to active pinned header/footer edges while rows scroll and clip inside.
  - `followsDrag` (default `true`) — tracks displaced rows during reorder drags
    (set `false` to keep the resting card rect and skip per-tick repaints).
  - `borderOnTop` (default `true`) — splits a `BoxDecoration`'s border so it
    paints above scrolling rows (selection/hover fills never cover card borders)
    while fill/shadow/gradient stay behind rows.
  - `clipBehavior` (`Clip?`, default `null`) — auto-selects `Clip.antiAlias`
    when `decoration` has a non-zero `borderRadius`, or no clip for square cards.
    Pass `Clip.none` to disable clipping or `Clip.hardEdge`/`Clip.antiAlias` to
    clip square cards.
  - `copyWith(...)` preserves dynamic resolvers on `MzSectionDecoration.builder`!
  - `MzSectionDecoration.lerp(a, b, t)` interpolates decoration & margin.
- **`MzSectionSpacing`** parameters:
  - `before` (default `0`) — main-axis space before the section header.
  - `afterHeader` (default `0`) — main-axis space between header and first row.
  - `beforeFooter` (default `0`) — main-axis space between last row and footer.
  - `after` (default `0`) — main-axis space after the section's closing row.
  - Shorthand: `MzSectionSpacing.around(value)` sets `before` and `after` to `value`.
  - All sides must be finite and `>= 0`. `copyWith(...)` preserves `.builder`
    resolvers; `MzSectionSpacing.lerp(a, b, t)` clamps extrapolated values to `>= 0`.

### 120 FPS Zero-Clip Card Pattern (`layout.padding` vs `margin`)

When rows sit inside a decorated section card, set `layout.padding` horizontally
to match or exceed `sectionDecoration.margin` instead of wrapping `MzSliver` in
`SliverPadding`. For rows that stay cleanly inside the card bounds (e.g. padded
inner rows away from rounded corners), `MzSliver` skips per-row clip layers
entirely and batches adjacent clipped rows into shared `ClipRectLayer`s:

```dart
import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart';

Widget buildSectionCards(int itemCount) => CustomScrollView(
  slivers: [
    MzSliver.builder(
      itemCount: itemCount,
      itemExtent: 48,
      itemKindBuilder: (i) {
        if (i % 10 == 0) return const MzSliverItemKind.header(level: 0);
        if (i % 10 == 9) return const MzSliverItemKind.footer(level: 0);
        return MzSliverItemKind.item;
      },
      layout: const MzListLayout(
        padding: EdgeInsets.symmetric(horizontal: 16),
        divider: MzSliverDivider(color: Color(0x14000000)),
      ),
      sectionDecoration: MzSectionDecoration.builder(
        (MzSectionInfo info) => MzSectionDecoration(
          decoration: BoxDecoration(
            color: info.depth == 0 ? Colors.white : const Color(0xFFF6F8FA),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x22000000)),
          ),
          margin: const EdgeInsets.symmetric(horizontal: 12),
          followsPin: true,
          borderOnTop: true,
        ),
      ),
      sectionSpacing: const MzSectionSpacing(
        before: 8,
        afterHeader: 4,
        beforeFooter: 4,
        after: 12,
      ),
      itemBuilder: (context, index) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text('Row $index'),
      ),
    ),
  ],
);
```

## Tree & Thread Guides (`MzTreeGuides`)

Paint-only tree and conversation-thread connector lines draw directly on
`RenderMzSliver`'s canvas with zero extra widgets or `RenderObject`s per row
(and zero cost when `treeGuides == null`):

- Supply per-row hierarchy metadata via `treeInfoBuilder` on `MzSliver.builder`
  (or `MzSliverChildDelegate.treeInfoOf(int index)`), returning
  `MzTreeItemInfo(depth:, hasChildren:, expanded:, isLastSibling:, ancestorLines:, connectsToPrevious:, connectsToNext:)`.
- Pick a preset on `MzTreeGuides`:
  - `MzTreeGuides.solid(cornerRadius:)`, `MzTreeGuides.dashed(cornerRadius:)`,
    `MzTreeGuides.rounded(dashed:)` (orthogonal solid/dashed + sharp/rounded elbows).
  - `MzTreeGuides.rail(...)` (continuous vertical depth rails with optional
    O(1) gutter tap/hover callbacks `onGuideTap(index, level)` and
    `onGuideHover(index, level)` to collapse ancestor threads).
  - `MzTreeGuides.thread(...)` (avatar-center vertical connectors via `anchorX`
    / `anchorY` / `anchorGap` spanning variable item heights and
    `MzListLayout.spacing` / `MzSectionSpacing` gaps).
  - `MzTreeGuides.custom(painter: MzTreeGuidePainter)` for arbitrary `Canvas`
    drawing (optionally delegating to `MzTreeGuides.paintDefaultGuides`).
- Customize visual states with resting/hover/active solid colors or `Gradient`
  shaders (`color`, `gradient`, `hoverColor`, `hoverGradient`, `activeColor`,
  `activeGradient`, `strokeWidth`, `hoverStrokeWidth`, `activeStrokeWidth`),
  paint order (`MzTreeGuidePaintOrder.behindItems` / `.aboveItems`),
  paint-only `Listenable? repaint`, and progressive path-traveling branch glow via
  `MzTreeGuideHighlight(direction: MzTreeGlowDirection.parentToChild | childToParent | bidirectional, effect: MzTreeGlowEffect.comet | trace | beam | pulse, effectBuilder: MzTreeGlowEffectBuilder, pulseLength:, glowColor:, glowGradient:, duration:, curve:, repeat:, alwaysGlowWhen: MzTreeGuideGlowPredicate)`.
