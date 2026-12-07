# 120 FPS Performance, Pacing, Reuse, Transitions, Focus & Diagnostics

## Scaling to 100k–1M Rows at 120 FPS (O(1) per Frame)

1. **Declare extents**: provide `itemExtent` (uniform **plain items only**;
   headers/footers still measure dynamically) or `itemExtentBuilder` (all item
   kinds; returning `null` for an index falls back to measurement). Never pass
   both `itemExtent` and `itemExtentBuilder` (asserts).
2. **Enable lazy section indexing for large grouped lists**: provide
   `itemSectionBuilder` (and `itemSectionEndBuilder` when using pinned footers)
   so `MzSliver` reads only visible rows + surrounding headers/footers instead
   of scanning all N items per `dataVersion`:
   - `itemSectionBuilder(int index)` returns the **enclosing** section header
     index: `-1` (or `null`) for top-level items **and top-level headers**, or
     the parent header index for nested headers/items. **Never return `index`
     itself for a header** (throws an `AssertionError`).
   - `itemSectionEndBuilder(int index)` accepts **any item index** and returns
     the footer index closing `index`'s section (for a header, its enclosing
     section's footer; for a footer, `index` itself), or **`-1`** when that
     section has no footer or `index` is top-level. **Never return `null` for
     "no footer"** — `null` means "unknown" and triggers an O(N) full scan on
     the first pinned footer!
3. **Skip unnecessary keep-alives**: pass `addAutomaticKeepAlives: false` for
   read-only rows.
4. **Keep `dataVersion` stable** when only `layout` or non-structural state
   changes; bump `dataVersion` whenever items are inserted, removed, or moved.

```dart
import 'package:mz_slivers/mz_slivers.dart';

// Flat layout: [0: H0, 1: subH1, 2: itemA, 3: subF1, 4: itemB, 5: F0]
int? enclosingHeaderOf(int index) => switch (index) {
  0 => -1,      // top-level header -> -1 (NEVER 0!)
  1 => 0,       // nested header -> parent header 0 (NEVER 1!)
  2 || 3 => 1,  // item & closing footer inside subH1
  4 || 5 => 0,  // item & closing footer inside H0
  _ => -1,
};

int? closingFooterOf(int index) => switch (index) {
  0 => -1,      // top-level header has no enclosing section -> -1 (NOT null!)
  1 => 5,       // subH1 lives inside H0, whose footer is 5
  2 || 3 => 3,  // item inside subH1 + footer 3 itself -> 3
  4 || 5 => 5,  // item inside H0 + footer 5 itself -> 5
  _ => -1,
};

MzSliverChildBuilderDelegate buildLazyGroupedDelegate(
  int count,
  MzSliverItemKind Function(int) kindOf,
) => MzSliverChildBuilderDelegate(
  childCount: count,
  itemKindBuilder: kindOf,
  itemExtentBuilder: (i) => kindOf(i).isItem ? 48.0 : 40.0,
  itemSectionBuilder: enclosingHeaderOf,
  itemSectionEndBuilder: closingFooterOf,
  builder: (context, index) => throw UnimplementedError(),
);
```

## Mount Pacing (`MzMountPacing`) & Skeletons (`MzSliverSkeleton`)

For heavy rows (rich cards, charts, editors), spread mounts across frames while
painting zero-widget skeleton bars or lightweight placeholders:

| `MzMountPacing` Parameter | Default | Purpose |
|---|---|---|
| `chunkedMountBudget` | `null` | Hard cap on real mounts & unmounts per frame (null = pace by measured time). |
| `mountTimeBudget` | `null` | Target mount time per frame (defaults: 3 ms offscreen/jump settle, 1 ms `progressiveMounting`, 4 ms `progressiveJumps`). |
| `progressiveMounting` | `false` | Pace newly visible rows (expand/filter/layout swap) and spread unmounts of dropped rows over frames. |
| `progressiveJumps` | `false` | Also pace visible rows after programmatic jumps (`jumpTo`, `revealIndex`). |
| `mountBudgetIncludesLayout` | `false` | Charge each new row's first layout + paint time against `mountTimeBudget` (for layout/text-heavy rows). |
| `placeholderBuilder` | `null` | `IndexedWidgetBuilder?` stand-in widget while deferred (`null` paints `MzSliver.skeleton` or blank). |
| `firstLayoutFrames` | `null` | Spread the initial viewport's mounts across N frames. |

`MzSliverSkeleton(color:, padding:, radius:, lines: 2, lineExtent: 10)` paints
skeleton bars directly in the sliver's canvas for unbuilt paced rows (supports
`copyWith`).

## Item Element Reuse (`MzSliverItemReuse`)

`itemReuse: MzSliverItemReuse(maxPooled: 24, reuseKeyOf: (i) => kindOf(i))`
parks dropped elements in a typed pool and hands them to newly entering rows of
the same `reuseKeyOf` value, avoiding full element teardown/inflation on fast
flings or scrollbar jumps (`maxPooled: null` defaults to the mounted window size).

- **Keying rule**: leave recycled row content **unkeyed** (or with a constant
  key) so `Widget.canUpdate` succeeds and `Element.updateChild` updates the
  pooled subtree in place! Keying the root content with a per-row `ValueKey(id)`
  forces the content subtree to unmount and remount on every recycled slot (only
  the sliver's outer wrappers reuse). For rows with local stateful widgets, key
  only that stateful descendant, or return `null` from `reuseKeyOf` to skip
  pooling those rows.
- **Automatic safety**: focused rows, kept-alive rows, pinned headers/footers,
  placeholders, and active reorder drag rows are never pooled; pooled rows have
  tickers muted and are excluded from focus traversal.

## Smooth Extent Easing (`MzExtentEasing`), Layout Transitions & Scroll Anchoring

- **`extentEasing: const MzExtentEasing()`**: for dynamically measured lists,
  prevents scrollbar thumb jumps as estimates refine and lays out from the
  bottom when scrolled/jumped to `maxScrollExtent`.
- **`layoutTransition: const AnimationStyle(duration: Duration(milliseconds: 260), curve: Curves.easeInOut)`**:
  FLIP-animates visible items smoothly across `MzListLayout` ↔ `MzGridLayout` ↔
  `MzMasonryLayout` or column-count changes with zero widget rebuilds.
- **`scrollAnchoring: true`**: keeps the first visible non-pinned item still on
  screen when items are prepended or removed above the viewport (chat feeds,
  live logs, collapsing sections above). Always pair with stable item keys and
  `findChildIndexCallback` (do not combine `scrollAnchoring: true` with unkeyed
  rows).

```dart
import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart';

Widget buildHeavyOneMillionRowList({
  required int count,
  required bool isGrid,
  required Object dataVersion,
  required String Function(int) titleAt,
}) => CustomScrollView(
  slivers: [
    MzSliver.builder(
      itemCount: count,
      itemExtent: 56,
      dataVersion: dataVersion,
      addAutomaticKeepAlives: false,
      layout: isGrid
          ? MzGridLayout.count(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            )
          : const MzListLayout(spacing: 4),
      layoutTransition: const AnimationStyle(
        duration: Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      ),
      pacing: const MzMountPacing(
        progressiveMounting: true,
        progressiveJumps: true,
        mountTimeBudget: Duration(milliseconds: 2),
        mountBudgetIncludesLayout: true,
        firstLayoutFrames: 2,
      ),
      skeleton: const MzSliverSkeleton(lines: 2, lineExtent: 10),
      itemReuse: MzSliverItemReuse(maxPooled: 32, reuseKeyOf: (_) => 'row'),
      extentEasing: const MzExtentEasing(),
      // Unkeyed content updates in place on recycled pooled elements.
      itemBuilder: (context, index) => ListTile(title: Text(titleAt(index))),
    ),
  ],
);
```

## Pin-Aware Keyboard & Arrow Focus (`MzSliverFocus`)

| `MzSliverFocus` Parameter | Default | Purpose |
|---|---|---|
| `addTraversalOrders` | `false` | Wraps each item in `FocusTraversalOrder(NumericFocusOrder(index))`. |
| `moveFocusOnRemove` | `true` | Hands focus to the nearest surviving neighbour when a data update removes the focused row (keeps it alive in view). |
| `tabStop` | `null` | `MzTabStopCallback` (`FocusNode? Function(List<FocusNode>)`) — makes the sliver a single roving Tab stop. |
| `arrowKeyTraversal` | `false` | Enables Up/Down/Left/Right directional focus across rows/columns (including web). Traverses **single-line `TextField`s (`maxLines == 1`)** on Up/Down while preserving Left/Right caret movement and multi-line `TextField` Up/Down caret movement. Handles vertical, horizontal, LTR, RTL, and `reverse: true` axes! |

`MzMountPacing`, `MzSliverItemReuse`, and `MzSliverFocus` all support `copyWith(...)`.

## Scroll Containers, Axes & Physics Compatibility

`MzSliver` is verified across:

- `Axis.vertical` and `Axis.horizontal`, `reverse: true`/`false`, `Directionality` LTR & RTL, and `GrowthDirection.reverse` (slivers before `CustomScrollView.center`).
- `BouncingScrollPhysics` (iOS overscroll top & bottom with pinned chains and `followsPin` cards).
- `NestedScrollView` (`SliverOverlapAbsorber` + `SliverOverlapInjector` + pinned `SliverAppBar` + `revealIndex`).
- `TabBarView` / `PageView` with `AutomaticKeepAliveClientMixin` and `RefreshIndicator`.

## Diagnostics (`MzSliverCounters` & Debug Hooks)

For tests and performance profiling (never leave set in production or after
teardown — `debugAssertAllMzSliverVarsUnset(reason)` checks both in debug mode):

```dart
import 'package:mz_slivers/mz_slivers.dart';

Map<String, int> measureCounters(void Function() action) {
  final counters = debugMzSliverCounters = MzSliverCounters();
  try {
    action();
    return counters.toMap();
  } finally {
    counters.reset();
    debugMzSliverCounters = null;
    assert(
      debugAssertAllMzSliverVarsUnset('reset debug vars'),
      'mz_sliver debug variables must be unset',
    );
  }
}
```

- **`MzSliverCounters` fields**: `rowsBuilt`, `rowsMounted`, `rowsReused`,
  `rowsParked`, `rowsUnmounted`, `layouts`, `indexItemsCopied`; methods
  `toMap()`, `reset()`, `toString()`.
- **`debugMzSliverMountClock`**: `int Function()?` — injectable microsecond clock
  for deterministic `MzMountPacing` unit tests.
