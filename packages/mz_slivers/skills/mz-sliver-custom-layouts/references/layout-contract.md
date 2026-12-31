# `MzSliverLayout` Public Contract & Invariants

Every type below is exported by `package:mz_slivers/mz_slivers.dart`. Never
import `package:mz_slivers/src/...` or cast `MzItemLayoutSink` /
`MzSliverPaintContext` to internal types.

---

## 1. `MzSliverLayout` Complete Member Reference

`@immutable abstract class MzSliverLayout({EdgeInsetsGeometry padding = EdgeInsets.zero})`

### Required Overrides (2)

| Member | Contract |
|---|---|
| `double computeLayout({required SliverConstraints constraints, required TextDirection textDirection, required int itemCount, required MzItemExtentSource items, required MzItemLayoutSink sink})` | Call `sink.ensureSized(itemCount)`, write `naturalOffsets[i]`, `extents[i]`, `crossOffsets[i]`, `crossExtents[i]` for `0 <= i < itemCount`, and return `totalExtent` (end of last item + trailing padding + `items.spaceBefore(itemCount)`). The renderer stores the return value in `sink.totalExtent`. |
| `bool shouldRelayout(covariant MzSliverLayout oldLayout)` | Return `true` iff any geometry-affecting field differs. The renderer calls this **only** when `oldLayout.runtimeType == runtimeType`, so declare your concrete type (`bool shouldRelayout(MyLayout oldLayout)`). Returning `false` skips `computeLayout`. |

### Capability & Sizing Getters (10)

| Getter | Default | Exact Renderer Behavior |
|---|---|---|
| `EdgeInsetsGeometry padding` | `EdgeInsets.zero` | Passed via `super.padding`. Resolve with `padding.resolve(textDirection)` and map physical edges to main/cross axes (see §3). |
| `double? itemExtent` | `null` | Forces all **non-pinning** rows (plain items, loose/scrolling headers, and loose/scrolling footers) to this main-axis extent, overriding `delegate.extentOf`. Pinned headers and pinned footers ignore it. Must be finite and `>= 0` if non-null. |
| `double? estimatedItemExtent` | `null` | Initial estimate for unmeasured items (and scrolling headers without `estimatedHeaderExtent`) before any item is measured. When `null`, the renderer probes one item before first layout. Must be finite and `> 0`. |
| `double? estimatedHeaderExtent` | `null` | Initial estimate for unmeasured headers (pinned or scrolling) and pinned footers before any header/footer is measured. Must be finite and `> 0`. |
| `bool itemsHaveRigidMainExtent` | `false` | When `true`, plain items receive tight main-axis constraints matching `sink.extents[i]` (no measurement pass). **Note**: loose headers (`isHeader && !pinned`), loose footers (`isFooter && !pinned`), and pinned headers/footers still measure dynamically unless declared on the delegate — always read their extent from `items.extentOf(i)`! |
| `bool itemsHaveUniformCrossAxis` | `false` | When `true`, after `computeLayout` the renderer samples the **first non-pinned item** (plain item OR loose header/footer) and **first pinned item**, stores those two `(offset, extent)` pairs as scalars, and **frees** `crossOffsets`/`crossExtents` (saving `16 * itemCount` bytes). Keep `false` whenever any two non-pinned items can differ in cross offset or cross extent (multi-column layouts, or centered items paired with full-width loose headers). |
| `bool offsetsMonotonic` | `true` | `true` iff **both** `naturalOffsets[i]` AND ends `naturalOffsets[i] + extents[i]` are monotonically non-decreasing. Return `false` if a later item can end before an earlier one (e.g. waterfall/bento where a short item sits beside a taller earlier item); the renderer then builds running-max end bounds automatically. **`naturalOffsets[i]` itself MUST ALWAYS be non-decreasing regardless of this flag.** |
| `bool supportsTwoAxisReorder` | `false` | When `true`, drag proxies move freely in both axes, targets pick by rect containment instead of 1D gap interpolation, and 1D slot displacement is skipped unless `previewsReorder` is implemented. (`MzReorderConfig.allowDropInto` applies to 1-axis lists only.) |
| `bool reflowsOnReorder` | `false` | Return `true` if items after a reordered item reflow across columns/lanes (e.g. masonry/waterfall) rather than shifting into neighbor slots. |
| `bool previewsReorder` | `reflowsOnReorder` | When `true`, drag preview invokes `layoutReorderPreview(...)` instead of assuming items swap into neighbors' cells. Override to `true` for multi-column layouts whose sections/headers restart rows (e.g. grids, spotlight). |

### Lifecycle & Paint Hooks (4)

| Method | Default | When to Override |
|---|---|---|
| `void applyExtentChanges({required Map<int, double> extents, required SliverConstraints constraints, required TextDirection textDirection, required int itemCount, required MzItemExtentSource items, required MzItemLayoutSink sink})` | Lazily shifts all items after each changed index by cumulative delta and updates `sink.totalExtent`. | Override whenever offsets are **not** a simple 1D running sum (multi-column variable-height, waterfall, bento). Update `sink.extents`, `sink.naturalOffsets`, `sink.crossOffsets`/`sink.crossExtents` as needed, AND **`sink.totalExtent`**. The renderer automatically anchors visible scroll position and invalidates range bounds around this call. |
| `void layoutReorderPreview({required SliverConstraints constraints, required TextDirection textDirection, required int count, required MzItemExtentSource items, required MzItemLayoutSink sink, int start = 0, MzItemLayoutSink? laidOut})` | No-op | Override when `previewsReorder` is `true`. Lays out the first `count` items of the preview sequence into scratch `sink` (resuming from `laidOut` at `start` when `start > 0` for O(visible) performance, or computing `0..count`). Note: inside preview, `items.spaceBefore(i)` returns `0`; `items.extentOf(i)` and `items.kindOf(i)` return the reordered item's values. |
| `bool shouldRepaint(covariant MzSliverLayout oldLayout)` | `false` | Called **only** when `shouldRelayout` returned `false`. Return `true` when paint-only fields change (divider/rail color, thickness, indent). |
| `void paint(MzSliverPaintContext context)` | No-op | Paint layout-owned decorations (dividers, timeline rails, lane guides) **after scrolling rows and below pinned headers/footers**. |

---

## 2. Companion Public Interfaces

### `MzItemExtentSource` (abstract, constructible for unit tests)

- `double extentOf(int index)` — O(1), allocation-free. Returns the renderer's best-known main-axis extent (precedence: layout `itemExtent` for non-pinning rows → delegate `extentOf` → measured extent → running kind average → `estimatedHeaderExtent`/`estimatedItemExtent` → `0`).
- `MzSliverItemKind kindOf(int index)` — O(1), reads compiled index (never builds widgets). Check `!kind.isItem` for all headers & footers (pinned and loose), `kind.pinned` for pinning rows, `kind.isHeader`/`kind.isFooter`/`kind.level` for hierarchy.
- `double spaceBefore(int index)` — O(1), returns `MzSliver.sectionSpacing` gap before `index`, and for `index == itemCount` returns trailing section spacing after the last item. Defaults to `0`.

### `MzItemLayoutSink` (`abstract final class`, public `MzItemLayoutSink()` factory for tests)

- `void ensureSized(int itemCount)` — MUST call before writing. Reuses buffers when already sized.
- `Float64List naturalOffsets`, `extents`, `crossOffsets`, `crossExtents` — pre-allocated typed arrays. Accessing `naturalOffsets` settles any pending lazy shift first. **Warning**: on built-in lazy layouts, reading any of these dense array getters on `laidOut` materializes lazy `MzItemPlaces` into O(N) `Float64List` buffers; avoid reading them unnecessarily outside `computeLayout` / `applyExtentChanges` / `layoutReorderPreview`.
- `double totalExtent` (get/set) — assigned from `computeLayout`'s return value; MUST be updated explicitly inside custom `applyExtentChanges`.

### `MzSliverPaintContext` (`abstract interface class`)

- `Canvas canvas` — paint target (already translated/clipped for overlap & section boundaries).
- `SliverConstraints constraints`, `int itemCount`, `List<int> paintedItems` (cached **unmodifiable** view of laid-out item indices, unordered — safe for repeated or nested iteration inside `paint()`).
- `bool pinsAt(int index)` — whether `index` is a pinned header or pinned footer.
- `double paintedEndOf(int index)` — painted main-axis end of `index` in scroll offsets (includes active reorder drag displacement!).
- `void fillSpan(double start, double end, double crossStart, double crossEnd, Color color)` — fills a main-axis `[start, end]` (scroll offsets) × logical cross-axis `[crossStart, crossEnd]` rect, automatically clipping to `[0, paintExtent]` and mirroring cross coordinates in RTL!

---

## 3. Axis, GrowthDirection, Padding & RTL Rules

Resolve `EdgeInsetsGeometry padding` identically to Flutter's `RenderSliverPadding`:

```dart
import 'package:flutter/rendering.dart';

({double lead, double trail, double start, double cross}) resolveAxisPadding(
  EdgeInsetsGeometry padding,
  SliverConstraints constraints,
  TextDirection textDirection,
) {
  final p = padding.resolve(textDirection);
  final (lead, trail) = switch (applyGrowthDirectionToAxisDirection(
    constraints.axisDirection,
    constraints.growthDirection,
  )) {
    AxisDirection.down => (p.top, p.bottom),
    AxisDirection.up => (p.bottom, p.top),
    AxisDirection.right => (p.left, p.right),
    AxisDirection.left => (p.right, p.left),
  };
  final vertical = constraints.axis == Axis.vertical;
  return (
    lead: lead,
    trail: trail,
    start: vertical ? p.left : p.top,
    cross: vertical ? p.horizontal : p.vertical,
  );
}
```

- **Main axis**: `naturalOffsets[i]` ALWAYS grows from `0` along scroll progress; the sliver renderer handles flipping paint coordinates for `AxisDirection.up`/`left` and `GrowthDirection.reverse` automatically.
- **Cross axis**: `crossOffsets[i]` is **physical** (from left for vertical, from top for horizontal). Check `final rtlCross = axisDirectionIsReversed(constraints.crossAxisDirection);`:
  - For column `c` of `columns` with stride `colWidth + crossGap`:
    `crossOffset = pad.start + (rtlCross ? columns - 1 - c : c) * stride`
  - For arbitrary logical offset `logicalX` and width `cellWidth` inside `inner`:
    `crossOffset = rtlCross ? math.max(0.0, pad.start + inner - logicalX - cellWidth) : pad.start + logicalX`
- **Zero-width & zero-extent safety**: always guard `inner = math.max(0.0, cross - pad.cross)` and `colWidth = math.max(0.0, ...)`. Never divide by `0` or write negative/`NaN`/`Infinity` values into `sink`.

---

## 4. `layoutTransition` & Reorder Interactions

- **FLIP `layoutTransition`**: requires **zero** custom code on `MzSliverLayout`. Any layout type swap or `shouldRelayout == true` update automatically snapshots old `naturalOffsets`/`extents`/`crossOffsets` and animates visible rows without rebuilding them.
- **`layoutReorderPreview` buffer tip**: `sink` is a persistent scratch buffer reused across every drag-move frame. Checking `if (sink.extents.length < count) sink.ensureSized(count * 2);` (or `sink.ensureSized(count)`) avoids reallocations while dragging. If `start > 0 && laidOut != null`, you can resume from `start` (or back up to the start of `start`'s section/row) to keep drag previews O(visible) instead of O(N).
