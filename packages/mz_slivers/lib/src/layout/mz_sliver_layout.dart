/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/widgets/section_decoration.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart'
    show MzSectionSpace, MzSliverIndex;
import 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';
import 'package:mz_slivers/src/layout/item_places.dart' show MzAxisPadding;

const double _inf = double.infinity;

// ============================================================================
// MzSliverLayout — layout strategy
// ============================================================================

/// What an [MzSliverLayout] knows about the items it lays out.
///
/// The render object supplies one of these to [MzSliverLayout.computeLayout]
/// and [MzSliverLayout.applyExtentChanges]. Layouts query it for each item's
/// main-axis extent and kind without knowing about the renderer's
/// measurement caches or its compiled item index. Every query is O(1) and
/// allocation-free.
///
/// The renderer is the canonical implementation; implement this type only
/// to drive a layout directly, for example in a test.
abstract class MzItemExtentSource {
  /// Abstract const constructor, so subclasses can be const.
  const MzItemExtentSource();

  /// Best-known main-axis extent for item [index], in the precedence
  /// [MzSliverLayout.itemExtent] states.
  ///
  /// The renderer answers, for an item or a header that does not pin: the
  /// layout's [MzSliverLayout.itemExtent], else its declared extent
  /// ([MzSliverChildDelegate.extentOf]), else its measured extent, else the
  /// running
  /// average of measured items, else the layout's
  /// [MzSliverLayout.estimatedItemExtent], else the running average of measured
  /// pinned items, else `0`. When the average of measured items moves by more
  /// than a tenth, the items not measured yet follow it: a list's and a
  /// grid's places read the estimate as they place, a masonry lays out
  /// again past the rows the renderer keeps.
  ///
  /// For a header that scrolls, as for an item, except that
  /// [MzSliverLayout.estimatedHeaderExtent], when given, comes before the
  /// estimates. For a header or a footer that pins: its declared extent
  /// ([MzSliverChildDelegate.extentOf]), else its measured extent, else the
  /// running average of measured pinned items of its kind (then of the
  /// other kind), else [MzSliverLayout.estimatedHeaderExtent], else the
  /// average of measured items, else [MzSliverLayout.estimatedItemExtent],
  /// else `0`.
  double extentOf(int index);

  /// The kind of item [index].
  ///
  /// [MzSliverItemKind.pinned] headers and footers pin; [MzGridLayout] and
  /// [MzMasonryLayout] lay every header and footer across the cross axis.
  MzSliverItemKind kindOf(int index);

  /// Empty main-axis space to lay out just before item [index], or after
  /// the last item when [index] equals the item count
  /// ([MzSliver.sectionSpacing]).
  ///
  /// Zero for lists without such space.
  double spaceBefore(int index) => 0;
}

/// What an [MzSliverLayout] paints its own decorations with
/// ([MzSliverLayout.paint]): the sliver's canvas and the rows it painted,
/// as [PaintingContext] is a render object's.
///
/// The renderer is the only implementation. Every query but
/// [paintedItems] (O(rows laid out)) is O(1), and none allocates.
abstract interface class MzSliverPaintContext {
  /// The canvas the rows painted on.
  Canvas get canvas;

  /// The sliver's constraints in this paint.
  SliverConstraints get constraints;

  /// How many items the list has.
  int get itemCount;

  /// The items whose rows are laid out for this paint (pinned ones too),
  /// in no particular order.
  List<int> get paintedItems;

  /// Whether item [index] pins: a header or a footer that pins.
  bool pinsAt(int index);

  /// Where item [index] (one of [paintedItems]) ends on the main axis as
  /// painted, in scroll offsets from the sliver's start: its laid-out end
  /// plus a reorder drag's displacement.
  double paintedEndOf(int index);

  /// Fills the main-axis span from [start] to [end] (scroll offsets from
  /// the sliver's start) and the cross-axis span from [crossStart] to
  /// [crossEnd] (from the cross axis's start, mirrored in right-to-left
  /// cross axes) with [color], cut to what the sliver paints.
  void fillSpan(
    double start,
    double end,
    double crossStart,
    double crossEnd,
    Color color,
  );
}

/// Package-internal extensions to [MzSliverPaintContext] used by built-in
/// layouts to honor non-pinning headers/footers, section spacing, layout
/// padding, and section decoration clipping without widening the public API.
@internal
abstract interface class MzInternalPaintContext
    implements MzSliverPaintContext {
  /// Ambient text direction of the sliver.
  TextDirection get textDirection;

  /// Whether a divider after [index] sits next to a header/footer (pinned or
  /// loose) or crosses a section spacing gap.
  bool isDividerBoundary(int index);

  /// Like [fillSpan], clipped to the enclosing section decoration's rounded
  /// card when [item] sits inside one.
  void fillItemSpan(
    int item,
    double start,
    double end,
    double crossStart,
    double crossEnd,
    Color color,
  );
}

/// Whether an item of [items], laid out into [sink], spans the cross axis
/// of a grid or masonry layout and closes the run of cells before it:
/// headers, footers (also those that do not pin) and section starts.
bool Function(int index) _spanTest(
  MzItemExtentSource items,
  MzItemExtents sink,
) => switch (sink.index) {
  null => (i) => !items.kindOf(i).isItem,
  final idx when !idx.hasLooseSections => (i) => idx.flagsAt(i) != 0,
  final idx => idx.isBoundary,
};

/// The renderer's storage behind [sink]: the one kind of sink there is
/// ([MzItemLayoutSink] is final and makes an [MzItemExtents]), whose
/// package-internal reads the built-in layouts use.
MzItemExtents _store(MzItemLayoutSink sink) => sink as MzItemExtents;

/// Sizes [sink], scratch a reorder preview writes every item of, for at
/// least [count] items, doubling so that a drag reaching further
/// reallocates rarely.
void _reservePreview(MzItemLayoutSink sink, int count) {
  if (sink.extents.length < count) sink.ensureSized(2 * count);
}

/// Resolves [padding] like `RenderSliverPadding`: [textDirection] picks the
/// physical sides, and the axis directions of [constraints] map them onto
/// the main and cross axes.
MzAxisPadding _resolvePadding(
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
  final v = constraints.axis == Axis.vertical;
  return (
    lead: lead,
    trail: trail,
    start: v ? p.left : p.top,
    cross: v ? p.horizontal : p.vertical,
  );
}

/// Layout strategy for an [MzSliver].
///
/// Encodes how items are turned into row offsets and sizes:
///
///   * [MzListLayout] — one item per row, full-width (the "classic"
///     sliver layout).
///   * [MzGridLayout] — items pack into a grid; headers, footers and
///     section starts stay full-width.
///   * [MzMasonryLayout] — items go into the shortest of several columns.
///
/// Custom layouts (staggered, table) extend [MzSliverLayout] and override
/// [computeLayout] and optionally [applyExtentChanges]. See
/// `doc/custom_layout.md` for a worked example.
///
/// Like [SliverGridDelegate], a layout is an immutable configuration: the
/// renderer compares a new layout with the old one through [shouldRelayout]
/// and [shouldRepaint], so a list may build a new instance on every build.
///
/// **Why it's split from data.** A layout swap (list ↔ grid, column-count
/// change, padding tweak) leaves the data identical. Only the renderer
/// re-runs layout; items are neither re-indexed nor remapped. Pair with a
/// stable [MzSliverChildDelegate] instance to get the win.
@immutable
abstract class MzSliverLayout {
  /// Creates a layout with the given outer [padding].
  const MzSliverLayout({this.padding = EdgeInsets.zero});

  /// Padding around each maximal run of items.
  ///
  /// Resolved like [SliverPadding.padding]: the ambient text direction
  /// resolves an [EdgeInsetsDirectional], and the scroll direction maps the
  /// physical sides onto the main axis. In a list scrolling down, `top` and
  /// `bottom` are main-axis gaps between a pinned (or, in grids, full-width)
  /// item and the run of items that follows or precedes it, and `left` and
  /// `right` inset every item of the run, while those items stay flush at
  /// the full cross extent.
  final EdgeInsetsGeometry padding;

  /// Main-axis extent assumed for an item or a header that is measured and
  /// has not been laid out yet, while no measured item of its kind gives a
  /// running average, or null: the app's estimate (an estimated height).
  ///
  /// When null, the renderer measures one item before its first layout to
  /// start the average. [MzListLayout], [MzGridLayout] and
  /// [MzMasonryLayout] take it as a constructor argument.
  double? get estimatedItemExtent => null;

  /// Main-axis extent every row that does not pin (items, and headers that
  /// scroll) takes in this layout, over what the delegate declares, or
  /// null: a size the layout forces, so that one delegate can size its rows
  /// differently in another layout (a list of fixed rows that a masonry
  /// shows at their own heights) and a layout swap still reuses its index.
  ///
  /// Where a row's main extent comes from, first to last (stated here
  /// once):
  ///
  ///  1. this layout's [itemExtent] (rows that do not pin);
  ///  2. the delegate's declared extent ([MzSliverChildDelegate.extentOf]:
  ///     its `itemExtent`, plain items, or `itemExtentBuilder`, any row);
  ///  3. the row's measured extent, estimated before it is measured from
  ///     the rows measured so far, else [estimatedItemExtent] (headers,
  ///     pinned or not, and footers that pin: [estimatedHeaderExtent]).
  ///
  /// The list knows a row is a header once it reads the row's kind: with
  /// `itemSectionBuilder` it reads kinds as rows show, so a header not
  /// read yet is estimated as an item.
  ///
  /// Headers and footers that pin never take it: it is item-shaped. A
  /// grid's cells take the grid delegate's extent instead. [MzListLayout]
  /// takes it as a constructor argument.
  double? get itemExtent => null;

  /// Main-axis extent assumed for a header (pinned or not) or a footer
  /// that pins and is measured, before it is laid out, while no measured
  /// header or footer gives a running average (a header that scrolls: in
  /// any case), or null: the app's estimate for its section rows (finite
  /// and > 0), as [estimatedItemExtent] is for its items.
  ///
  /// When null, the renderer measures one header or footer before its
  /// first layout to start the average. [MzListLayout], [MzGridLayout] and
  /// [MzMasonryLayout] take it as a constructor argument.
  double? get estimatedHeaderExtent => null;

  /// Whether items have a layout-imposed main-axis extent (grid mode).
  ///
  /// The renderer uses this to decide between tight layout constraints
  /// (forcing the item to that size) and measure-style constraints
  /// (letting the item self-size).
  bool get itemsHaveRigidMainExtent => false;

  /// Whether all items share at most **two** distinct cross-axis
  /// configurations — one for items and one for pinned items.
  ///
  /// When `true`, the renderer extracts those two configurations as
  /// scalars after [computeLayout] and frees the per-item
  /// `crossOffsets` / `crossExtents` arrays — a memory win of
  /// `2 × 8 × itemCount` bytes (160 KB at 10k items) for list-shaped
  /// layouts.
  ///
  /// Defaults to `false` (safe — renderer keeps the per-item arrays).
  /// Custom layouts with uniform cross-axis can opt in by overriding.
  bool get itemsHaveUniformCrossAxis => false;

  /// Whether this layout positions items in **two axes** (grid, wrap,
  /// masonry, etc.).
  ///
  /// When `true`, the reorder system:
  ///
  ///   * Lets the dragged proxy follow the pointer in both axes (no clamp
  ///     to the scroll direction).
  ///   * Picks the gap target by **rect containment** of the pointer
  ///     against each cell.
  ///   * **Skips per-item displacement** — items don't shift to make room
  ///     (there's no single direction to shift along in a 2-D layout). The
  ///     drop indicator carries the visual feedback instead.
  bool get supportsTwoAxisReorder => false;

  /// Whether item ends (`naturalOffsets[i] + extents[i]` of
  /// [MzItemLayoutSink]) never decrease with the item index, as well as the
  /// item offsets, letting the renderer binary-search the visible range
  /// directly.
  ///
  /// Layouts whose later items can end before earlier ones (masonry, where
  /// a short tile in one column ends above a tall tile before it in
  /// another) return `false`; the renderer then bounds the search with the
  /// running maximum of item ends. Offsets must never decrease either
  /// way.
  bool get offsetsMonotonic => true;

  /// Computes per-item offsets, sizes, and cross-axis positions.
  ///
  /// Writes into [sink]'s pre-allocated typed arrays — no allocation per
  /// call. Called by the render object when the item list, cross-axis
  /// extent, text direction or layout strategy changes. Extent changes
  /// from measurement during steady-state scroll go through
  /// [applyExtentChanges] instead.
  ///
  /// [textDirection] resolves a directional [padding].
  ///
  /// Returns the total scroll extent: the end of the last item plus any
  /// trailing padding and spacing, as a [SliverGridLayout] reports its
  /// `computeMaxScrollOffset`. The renderer stores it as the sink's
  /// [MzItemLayoutSink.totalExtent].
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  });

  /// Applies a batch of measured main-axis extents to the layout the last
  /// [computeLayout] wrote into [sink].
  ///
  /// [extents] maps item indices to their **new** extents. The layout only
  /// places: the renderer keeps the rows the user saw in place, as
  /// [RenderSliverList] keeps the children it laid out, by correcting the
  /// scroll offset by how far the first row it laid out in the previous
  /// layout moved.
  ///
  /// The default implementation sets the new extents and moves every item
  /// after a change by the changes before it (the items after the last
  /// change together, lazily). It works for any layout where the
  /// [MzItemLayoutSink.naturalOffsets] array is monotonically
  /// non-decreasing and each item's end equals
  /// `naturalOffsets[i] + extents[i]`. [MzListLayout] and [MzGridLayout]
  /// both fit; [MzMasonryLayout] overrides it.
  void applyExtentChanges({
    required Map<int, double> extents,
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    if (extents.isNotEmpty && itemCount > 0) {
      _store(sink).applyExtentChangesLazily(extents);
    }
  }

  // ---- Reorder preview ---------------------------------------------------
  //
  // How a drag previews a move ([MzSliver.reorder]). The defaults suit a
  // layout whose items shift into their neighbour's place, as a list's do:
  // a custom layout overrides them only when that is not so.

  /// Whether every item after a reordered one moves to a new place (a
  /// masonry, where each tile goes to the column that ends first), rather
  /// than items shifting into each other's places (lists, grids). The drag
  /// then follows the items at their preview places. False by default.
  bool get reflowsOnReorder => false;

  /// Whether a reorder previews by laying out the reordered sequence with
  /// [layoutReorderPreview] (masonry; grids, whose section starts restart
  /// the cells) rather than by shifting items into their neighbour's place
  /// (lists). Defaults to [reflowsOnReorder].
  bool get previewsReorder => reflowsOnReorder;

  /// For layouts that [previewsReorder]: lays out the first [count] items
  /// of a reordered sequence, whose extents and kinds [items] gives, into
  /// [sink], as [computeLayout] lays out the list's own items. [sink] is
  /// scratch that one drag keeps between its previews.
  ///
  /// When [start] is above zero, the sequence begins with the list's own
  /// first [start] items, which [laidOut] holds this layout's result for:
  /// the layout resumes after those items instead of laying them out
  /// again, and [items] is read from [start] on.
  ///
  /// The default does nothing, as a layout that does not [previewsReorder]
  /// is not asked.
  void layoutReorderPreview({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int count,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
    int start = 0,
    MzItemLayoutSink? laidOut,
  }) {}

  /// Whether this layout lays the items out differently than [oldLayout],
  /// so the renderer must run [computeLayout] again.
  ///
  /// The renderer calls this only when [oldLayout] has the same runtime
  /// type as this layout; a layout of another type always lays out again.
  /// Compare every field that affects item geometry.
  ///
  /// See also:
  ///
  ///   * [SliverGridDelegate.shouldRelayout], the same contract for grids.
  bool shouldRelayout(covariant MzSliverLayout oldLayout);

  /// Whether this layout paints differently than [oldLayout] while laying
  /// out the same, so the renderer must repaint.
  ///
  /// Called only when [shouldRelayout] returned false. The default returns
  /// false; [MzListLayout] repaints when its [MzListLayout.divider]
  /// changes.
  ///
  /// See also:
  ///
  ///   * [CustomPainter.shouldRepaint], the same contract for painters.
  bool shouldRepaint(covariant MzSliverLayout oldLayout) => false;

  /// Paints this layout's own decorations over the scrolling rows, as
  /// [CustomPainter.paint] paints: after the rows, below the pinned ones.
  /// [MzListLayout] paints its [MzListLayout.divider]s. The default paints
  /// nothing.
  void paint(MzSliverPaintContext context) {}

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzSliverLayout')}(padding: $padding)';
}

// ============================================================================
// List layout — one item per row, full-width
// ============================================================================

/// Classic sliver layout: each item occupies a full-width row.
///
/// Pinned headers / footers stay flush at full cross extent; other items
/// (items and section starts) inset by [padding] on the cross axis and
/// have [spacing] inserted between them.
final class MzListLayout extends MzSliverLayout {
  /// Creates a list layout.
  ///
  /// [spacing] is the main-axis gap inserted between consecutive
  /// non-pinning items; must be non-negative. Item extents are declared
  /// by the items ([MzSliverChildDelegate.extentOf], as
  /// `SliverFixedExtentList.itemExtent` is the list's): the layout places
  /// them. [itemExtent], when given (finite and >= 0), overrides them in
  /// this layout for the rows that do not pin
  /// ([MzSliverLayout.itemExtent]).
  ///
  /// [estimatedItemExtent], when given, is the extent assumed for rows that
  /// measure, before they do (see [MzSliverLayout.estimatedItemExtent]),
  /// and [estimatedHeaderExtent] the one for the headers and footers that
  /// pin.
  const MzListLayout({
    this.spacing = 0,
    super.padding,
    this.divider,
    this.itemExtent,
    this.estimatedItemExtent,
    this.estimatedHeaderExtent,
  }) : assert(
         spacing >= 0 && spacing < _inf,
         'spacing must be finite and >= 0',
       ),
       assert(
         itemExtent == null || (itemExtent >= 0 && itemExtent < _inf),
         'itemExtent must be null, or finite and >= 0',
       ),
       assert(
         estimatedItemExtent == null ||
             (estimatedItemExtent > 0 && estimatedItemExtent < _inf),
         'estimatedItemExtent must be null, or finite and > 0',
       ),
       assert(
         estimatedHeaderExtent == null ||
             (estimatedHeaderExtent > 0 && estimatedHeaderExtent < _inf),
         'estimatedHeaderExtent must be null, or finite and > 0',
       );

  @override
  final double? itemExtent;

  @override
  final double? estimatedItemExtent;

  @override
  final double? estimatedHeaderExtent;

  /// Line painted between consecutive items (not next to headers or
  /// footers), centred in the [spacing] gap. Painted by the sliver: no
  /// widget per row. Changing only the divider repaints without relayout.
  final MzSliverDivider? divider;

  /// Main-axis gap inserted *between* two consecutive non-pinning items
  /// (items and headers that do not pin).
  ///
  /// Headers and footers stay flush against adjacent items: only a
  /// transition between two non-pinning items adds the gap.
  final double spacing;

  @override
  bool get itemsHaveUniformCrossAxis => true;

  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    final pad = _resolvePadding(padding, constraints, textDirection);
    final cross = constraints.crossAxisExtent;
    final store = _store(sink);
    final index = store.index;
    return (store.placesFor(itemCount)..layOut(
          items.extentOf,
          (i) => index != null ? index.flagsAt(i) != 0 : items.kindOf(i).pinned,
          pad: pad,
          rigid: itemExtent != null,
          spacing: spacing,
          cellCross: (cross - pad.cross).clamp(0.0, cross),
          crossExtent: cross,
        ))
        .totalExtent;
  }

  @override
  bool shouldRelayout(MzListLayout oldLayout) =>
      spacing != oldLayout.spacing ||
      padding != oldLayout.padding ||
      itemExtent != oldLayout.itemExtent ||
      estimatedItemExtent != oldLayout.estimatedItemExtent ||
      estimatedHeaderExtent != oldLayout.estimatedHeaderExtent;

  @override
  bool shouldRepaint(MzListLayout oldLayout) => divider != oldLayout.divider;

  /// Paints [divider] in the [spacing] gap between consecutive items.
  @override
  void paint(MzSliverPaintContext context) {
    final divider = this.divider;
    if (divider == null || divider.thickness <= 0 || divider.color.a == 0) {
      return;
    }
    final internal = context is MzInternalPaintContext ? context : null;
    final pad = _resolvePadding(
      padding,
      context.constraints,
      internal?.textDirection ?? TextDirection.ltr,
    );
    final rtlCross = axisDirectionIsReversed(
      context.constraints.crossAxisDirection,
    );
    final crossStart =
        (rtlCross ? pad.cross - pad.start : pad.start) + divider.indent;
    final crossEnd =
        context.constraints.crossAxisExtent -
        (rtlCross ? pad.start : pad.cross - pad.start) -
        divider.endIndent;
    final last = context.itemCount - 1;
    for (final i in context.paintedItems) {
      if (i >= last) continue;
      if (internal != null
          ? internal.isDividerBoundary(i)
          : context.pinsAt(i) || context.pinsAt(i + 1)) {
        continue;
      }
      final start = context.paintedEndOf(i) + (spacing - divider.thickness) / 2;
      final end = start + divider.thickness;
      final color = divider.color;
      internal != null
          ? internal.fillItemSpan(i, start, end, crossStart, crossEnd, color)
          : context.fillSpan(start, end, crossStart, crossEnd, color);
    }
  }

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzListLayout')}(spacing: $spacing, '
      'padding: $padding, divider: $divider, itemExtent: $itemExtent, '
      'estimatedItemExtent: $estimatedItemExtent, '
      'estimatedHeaderExtent: $estimatedHeaderExtent)';
}

// ============================================================================
// Masonry layout — measured items in the shortest column
// ============================================================================

/// Decides how many columns an [MzMasonryLayout] has, as a
/// [SliverGridDelegate] decides the tiles of an [MzGridLayout].
///
/// The layout asks once per layout pass, with the sliver's constraints
/// whose cross extent is inside the layout's padding, and the layout's
/// [MzMasonryLayout.crossAxisSpacing]. A delegate is an immutable
/// configuration: [shouldRelayout] tells a new one from an old one, so a
/// list may build a new delegate on every build.
///
/// See also:
///
///   * [MzMasonryGridDelegateWithFixedCrossAxisCount], a fixed number of
///     columns.
///   * [MzMasonryGridDelegateWithMaxCrossAxisExtent], as many columns as
///     fit a maximum column width.
@immutable
abstract class MzMasonryGridDelegate {
  /// Abstract const constructor, so subclasses can be const.
  const MzMasonryGridDelegate();

  /// The number of columns for [constraints], with [crossAxisSpacing]
  /// between them; at least 1.
  int getCrossAxisCount(SliverConstraints constraints, double crossAxisSpacing);

  /// Whether this delegate can give a different count than [oldDelegate]
  /// for the same constraints.
  ///
  /// Called only when [oldDelegate] has the same runtime type.
  bool shouldRelayout(covariant MzMasonryGridDelegate oldDelegate);
}

/// [MzMasonryGridDelegate] with a fixed number of columns, like
/// [SliverGridDelegateWithFixedCrossAxisCount].
class MzMasonryGridDelegateWithFixedCrossAxisCount
    extends MzMasonryGridDelegate {
  /// Creates a delegate of [crossAxisCount] columns.
  const MzMasonryGridDelegateWithFixedCrossAxisCount({
    required this.crossAxisCount,
  }) : assert(crossAxisCount > 0, 'crossAxisCount must be > 0');

  /// The number of columns.
  final int crossAxisCount;

  @override
  int getCrossAxisCount(
    SliverConstraints constraints,
    double crossAxisSpacing,
  ) => crossAxisCount;

  @override
  bool shouldRelayout(
    MzMasonryGridDelegateWithFixedCrossAxisCount oldDelegate,
  ) => crossAxisCount != oldDelegate.crossAxisCount;

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzMasonryGridDelegate')}'
      '(crossAxisCount: $crossAxisCount)';
}

/// [MzMasonryGridDelegate] with as many columns as keep each one at most
/// [maxCrossAxisExtent] wide, like
/// [SliverGridDelegateWithMaxCrossAxisExtent]: the count is the cross
/// extent divided by `maxCrossAxisExtent + crossAxisSpacing`, rounded up,
/// and at least 1.
class MzMasonryGridDelegateWithMaxCrossAxisExtent
    extends MzMasonryGridDelegate {
  /// Creates a delegate of columns at most [maxCrossAxisExtent] wide.
  const MzMasonryGridDelegateWithMaxCrossAxisExtent({
    required this.maxCrossAxisExtent,
  }) : assert(
         maxCrossAxisExtent > 0 && maxCrossAxisExtent < _inf,
         'maxCrossAxisExtent must be finite and > 0',
       );

  /// The largest width of a column.
  final double maxCrossAxisExtent;

  @override
  int getCrossAxisCount(
    SliverConstraints constraints,
    double crossAxisSpacing,
  ) => math.max(
    1,
    (constraints.crossAxisExtent / (maxCrossAxisExtent + crossAxisSpacing))
        .ceil(),
  );

  @override
  bool shouldRelayout(
    MzMasonryGridDelegateWithMaxCrossAxisExtent oldDelegate,
  ) => maxCrossAxisExtent != oldDelegate.maxCrossAxisExtent;

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzMasonryGridDelegate')}'
      '(maxCrossAxisExtent: $maxCrossAxisExtent)';
}

/// Staggered grid: items keep their measured main-axis extent and each one
/// goes into the column that currently ends first. Headers, footers and
/// section starts span the full cross axis and start a fresh run of
/// columns.
///
/// The [gridDelegate] gives the number of columns from the constraints
/// (a fixed count, or as many as fit a column width), as Flutter's grids
/// take a [SliverGridDelegate]. A new cross extent lays the items out
/// again, in the new number of columns when it changes.
///
/// Unmeasured items count as the running average of measured items, or
/// [estimatedItemExtent] before any is measured. When measurements arrive
/// the layout reflows from the first changed item to the end of its run,
/// moves the rest rigidly, and keeps the first visible item still.
///
/// Stability is the bar, not the greedy order: once an item is placed it
/// keeps its column, and a measurement above the view settles in the
/// items above it (nothing on screen moves). So after a far jump the
/// columns can differ from those a fresh layout of the same extents would
/// choose; each column stays contiguous, and a new layout (other columns,
/// a new cross extent, other data) places every item greedily again.
///
/// Drag reorder reflows: while an item is dragged, every following item
/// animates to the place it would take with the item dropped at the hovered
/// position.
final class MzMasonryLayout extends MzSliverLayout {
  /// Creates a masonry layout whose [gridDelegate] gives the columns.
  const MzMasonryLayout({
    required this.gridDelegate,
    this.mainAxisSpacing = 0,
    this.crossAxisSpacing = 0,
    this.estimatedItemExtent = 100,
    this.estimatedHeaderExtent,
    super.padding,
  }) : assert(
         mainAxisSpacing >= 0 && mainAxisSpacing < _inf,
         'mainAxisSpacing must be finite and >= 0',
       ),
       assert(
         crossAxisSpacing >= 0 && crossAxisSpacing < _inf,
         'crossAxisSpacing must be finite and >= 0',
       ),
       assert(
         estimatedItemExtent > 0 && estimatedItemExtent < _inf,
         'estimatedItemExtent must be finite and > 0',
       ),
       assert(
         estimatedHeaderExtent == null ||
             (estimatedHeaderExtent > 0 && estimatedHeaderExtent < _inf),
         'estimatedHeaderExtent must be null, or finite and > 0',
       );

  /// A masonry layout with [crossAxisCount] columns (a
  /// [MzMasonryGridDelegateWithFixedCrossAxisCount]).
  ///
  /// Non-`const` for the same Dart limitation as [GridView.count] (building a
  /// nested delegate from parameters in a `const` initializer is disallowed);
  /// use `const MzMasonryLayout(gridDelegate: ...)` for compile-time constants.
  MzMasonryLayout.count({
    required int crossAxisCount,
    double mainAxisSpacing = 0,
    double crossAxisSpacing = 0,
    double estimatedItemExtent = 100,
    double? estimatedHeaderExtent,
    EdgeInsetsGeometry padding = EdgeInsets.zero,
  }) : this(
         gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
           crossAxisCount: crossAxisCount,
         ),
         mainAxisSpacing: mainAxisSpacing,
         crossAxisSpacing: crossAxisSpacing,
         estimatedItemExtent: estimatedItemExtent,
         estimatedHeaderExtent: estimatedHeaderExtent,
         padding: padding,
       );

  /// A masonry layout with as many columns as fit [maxCrossAxisExtent] (a
  /// [MzMasonryGridDelegateWithMaxCrossAxisExtent]).
  ///
  /// Non-`const` like [GridView.extent]; use `const MzMasonryLayout(...)` with
  /// a `const` [gridDelegate] for compile-time constants.
  MzMasonryLayout.extent({
    required double maxCrossAxisExtent,
    double mainAxisSpacing = 0,
    double crossAxisSpacing = 0,
    double estimatedItemExtent = 100,
    double? estimatedHeaderExtent,
    EdgeInsetsGeometry padding = EdgeInsets.zero,
  }) : this(
         gridDelegate: MzMasonryGridDelegateWithMaxCrossAxisExtent(
           maxCrossAxisExtent: maxCrossAxisExtent,
         ),
         mainAxisSpacing: mainAxisSpacing,
         crossAxisSpacing: crossAxisSpacing,
         estimatedItemExtent: estimatedItemExtent,
         estimatedHeaderExtent: estimatedHeaderExtent,
         padding: padding,
       );

  /// The number of columns: [MzMasonryGridDelegateWithFixedCrossAxisCount],
  /// [MzMasonryGridDelegateWithMaxCrossAxisExtent], or any subclass of
  /// [MzMasonryGridDelegate].
  final MzMasonryGridDelegate gridDelegate;

  /// Gap between items stacked in a column.
  final double mainAxisSpacing;

  /// Gap between columns.
  final double crossAxisSpacing;

  /// Extent assumed for items before any is measured.
  @override
  final double estimatedItemExtent;

  @override
  final double? estimatedHeaderExtent;

  @override
  bool get offsetsMonotonic => false;

  @override
  bool get supportsTwoAxisReorder => true;

  @override
  bool get reflowsOnReorder => true;

  /// A flow over [sink] for one layout pass.
  _MasonryFlow _flowFor(
    SliverConstraints constraints,
    TextDirection textDirection,
    MzItemExtents sink,
    bool Function(int index) spansAt, {
    MzSectionSpace? space,
    Float64List? offsets,
    double Function(int index)? extentOf,
    bool keepColumns = true,
  }) {
    final pad = _resolvePadding(padding, constraints, textDirection);
    final crossExtent = constraints.crossAxisExtent;
    final inner = math.max<double>(0, crossExtent - pad.cross);
    final columns = gridDelegate.getCrossAxisCount(
      constraints.copyWith(crossAxisExtent: inner),
      crossAxisSpacing,
    );
    assert(columns > 0, '$gridDelegate gave $columns columns');
    final colWidth = math.max<double>(
      0,
      (inner - crossAxisSpacing * (columns - 1)) / columns,
    );
    return _MasonryFlow(
      (
        columns: columns,
        spacing: mainAxisSpacing,
        colWidth: colWidth,
        stride: colWidth + crossAxisSpacing,
        mirrored: axisDirectionIsReversed(constraints.crossAxisDirection),
        pad: pad,
        span: crossExtent,
      ),
      sink,
      offsets ?? sink.naturalOffsets,
      spansAt,
      space: space,
      extentOf: extentOf,
      keepColumns: keepColumns,
    );
  }

  @override
  void layoutReorderPreview({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int count,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
    int start = 0,
    MzItemLayoutSink? laidOut,
  }) {
    final store = _store(sink);
    _reservePreview(store, count);
    final extents = store.extents;
    for (var i = start; i < count; i++) {
      extents[i] = items.extentOf(i);
    }
    final spansAt = _spanTest(items, store);
    final laidOutSpace = laidOut == null
        ? null
        : _store(laidOut).spaceForLayout;
    final flow = _flowFor(
      constraints,
      textDirection,
      store,
      spansAt,
      space: store.spaceForLayout ?? laidOutSpace,
      keepColumns: false,
    );
    if (start > 0) {
      final source = _store(laidOut!);
      // Place only through [start - 1] so a deferred masonry layout does not
      // settle all N items via [source.naturalOffsets] on every drag move.
      final prevOffset = (source..placeThrough(start - 1)).offsetAt(start - 1);
      final srcOffsets = source.deferred != null
          ? source.offsetStore
          : source.naturalOffsets;
      // Reuse [flow.spec] so we don't recompute padding or column count.
      flow
        ..offsets[start - 1] = prevOffset
        ..resumeFrom(
          _MasonryFlow(
            flow.spec,
            source,
            srcOffsets,
            spansAt,
            space: laidOutSpace,
          )..restoreBefore(start),
        );
    }
    for (var i = start; i < count; i++) {
      flow.place(i);
    }
  }

  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    final store = _store(sink)..ensureSized(itemCount);
    // Laid out again while the renderer keeps rows (new estimates), the
    // items through the kept ones stay and the rest are placed after
    // them; else every item goes to the column that ends first.
    final kept = store.keptRows;
    final from = kept.isEmpty ? 0 : kept.reduce(math.max) + 1;
    final space = store.spaceForLayout;
    final flow = _flowFor(
      constraints,
      textDirection,
      store,
      _spanTest(items, store),
      space: space,
      extentOf: items.extentOf,
      keepColumns: from > 0,
    )..restoreBefore(from);
    for (var i = from; i < itemCount; i++) {
      flow.place(i);
    }
    return flow.end + (space?[itemCount] ?? 0);
  }

  /// Places measured tiles the way [RenderSliverList] places children: a
  /// tile measured above the tiles the previous layout laid out in its
  /// column ([MzItemExtents.keptRows]) keeps its end, and the tiles not
  /// measured yet above it take the change ([_MasonryFlow.absorb]); any
  /// other change moves the tiles after it ([_reflow]). A measured tile
  /// keeps its column either way, so the tiles the user saw stay where
  /// they are.
  @override
  void applyExtentChanges({
    required Map<int, double> extents,
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    if (extents.isEmpty || itemCount == 0) return;
    final store = _store(sink);
    _MasonryFlow? made;
    _MasonryFlow flow() => made ??= _flowFor(
      constraints,
      textDirection,
      store,
      _spanTest(items, store),
      space: store.spaceForLayout,
      offsets: store.offsetStore,
      extentOf: items.extentOf,
    );
    final moved = [
      for (final j in extents.keys.toList()..sort((a, b) => b - a))
        if (extents[j] != store.extents[j] &&
            (store.keptRows.isEmpty || !flow().absorb(j, extents)))
          j,
    ];
    if (moved.isNotEmpty) {
      _reflow(moved.reversed, extents, itemCount, store, flow);
    }
  }

  void _reflow(
    Iterable<int> changed,
    Map<int, double> extents,
    int itemCount,
    MzItemExtents sink,
    _MasonryFlow Function() flow,
  ) {
    final first = changed.first;
    final after = changed.last + 1;
    var placement = sink.deferred;
    if (placement is! _MasonryPlacement) {
      final restored = flow()..restoreBefore(after);
      placement = _MasonryPlacement(restored, restored.copy(), sink, itemCount);
      if (placement.next.spec.stride > 0) sink.defer(placement, after);
    }
    sink.placeThrough(after - 1);
    var placed = sink.placedBefore;
    final next = placement.next;
    if (after < placed && next.spec.stride > 0) {
      placement.restartAt(after, placed);
      sink.defer(placement, after);
      placed = after;
    }
    for (final i in changed) {
      sink.extents[i] = extents[i]!;
    }
    next.restoreBefore(first);
    for (var i = first; i < placed; i++) {
      next.place(i);
    }
    sink
      ..invalidateRangeBounds(first)
      ..noteMoved(placed - first);
    placement.settleTotal(placed);
    if (placed == itemCount) sink.defer(null, placed);
  }

  @override
  bool shouldRelayout(MzMasonryLayout oldLayout) =>
      gridDelegate.runtimeType != oldLayout.gridDelegate.runtimeType ||
      gridDelegate.shouldRelayout(oldLayout.gridDelegate) ||
      mainAxisSpacing != oldLayout.mainAxisSpacing ||
      crossAxisSpacing != oldLayout.crossAxisSpacing ||
      estimatedItemExtent != oldLayout.estimatedItemExtent ||
      estimatedHeaderExtent != oldLayout.estimatedHeaderExtent ||
      padding != oldLayout.padding;

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzMasonryLayout')}('
      'gridDelegate: $gridDelegate, mainAxisSpacing: $mainAxisSpacing, '
      'crossAxisSpacing: $crossAxisSpacing, '
      'estimatedItemExtent: $estimatedItemExtent, '
      'estimatedHeaderExtent: $estimatedHeaderExtent, padding: $padding)';
}

typedef _Frontier = (int, double, bool, Float64List, double);

/// The items of an [MzMasonryLayout] past those placed after a
/// measurement ([MzMasonryLayout._reflow]).
final class _MasonryPlacement extends MzDeferredPlacement {
  _MasonryPlacement(this.next, this.stale, this.sink, this.itemCount)
    : staleTotal = sink.totalExtent;

  final _MasonryFlow next;
  final _MasonryFlow stale;
  final MzItemExtents sink;
  final int itemCount;
  double staleTotal;

  /// Saved [stale] states at earlier placement frontiers (strictly decreasing
  /// `at`, all `> placed`), capped at [_kMaxFrontiers] by merging adjacent
  /// frontiers so memory stays O(1) while keeping [staleTotal] exact.
  final List<_Frontier> _frontiers = [];
  static const int _kMaxFrontiers = 64;

  void restartAt(int index, int placed) {
    var cursor = placed;
    while (cursor < itemCount &&
        _frontiers.length >= _kMaxFrontiers &&
        _frontiers.last.$1 > cursor) {
      final target = _frontiers.last.$1;
      place(cursor, target);
      cursor = target;
    }
    if (cursor < itemCount) {
      _frontiers.add((
        cursor,
        stale.y,
        stale.inRun,
        Float64List.fromList(stale.bottoms),
        staleTotal,
      ));
    }
    next.restoreBefore(index);
    stale.resumeFrom(next);
    staleTotal = sink.totalExtent;
  }

  @override
  void place(int from, int to) {
    for (var i = from; i <= to; i++) {
      while (_frontiers.isNotEmpty && _frontiers.last.$1 == i) {
        final (_, y, inRun, bottoms, total) = _frontiers.removeLast();
        stale
          ..y = y
          ..inRun = inRun
          ..bottoms.setAll(0, bottoms);
        staleTotal = total;
      }
      if (i < to) {
        stale.follow(i);
        next.place(i);
      }
    }
    settleTotal(to);
  }

  void settleTotal(int placed) {
    sink.totalExtent = placed == itemCount
        ? next.end + (next.space?[itemCount] ?? 0)
        : math.max(0, staleTotal + next.end - stale.end);
  }
}

bool _sectionBreak(MzSliverIndex? idx, int i) =>
    i > 0 &&
    idx != null &&
    i < idx.itemCount &&
    idx.sectionParentAt(i) != idx.sectionParentAt(i - 1);

/// Geometry spec shared by a [_MasonryFlow] and its copies.
typedef _MasonrySpec = ({
  int columns,
  double spacing,
  double colWidth,
  double stride,
  bool mirrored,
  MzAxisPadding pad,
  double span,
});

/// The column flow of [MzMasonryLayout] over a sink: places items one by
/// one from the extents in the sink, keeping each column's end.
final class _MasonryFlow {
  _MasonryFlow(
    this.spec,
    this.store,
    this.offsets,
    this.spansAt, {
    this.space,
    this.extentOf,
    this.keepColumns = true,
  }) : extents = store.extents,
       crossOffsets = store.crossOffsets,
       crossExtents = store.crossExtents,
       bottoms = Float64List(spec.columns);

  final _MasonrySpec spec;
  final MzItemExtents store;
  final Float64List offsets;
  final bool Function(int index) spansAt;
  final MzSectionSpace? space;
  final double Function(int index)? extentOf;
  final bool keepColumns;
  final Float64List extents;
  final Float64List crossOffsets;
  final Float64List crossExtents;
  final Float64List bottoms;
  double y = 0;
  bool inRun = false;

  double _runEnd() {
    var end = bottoms[0];
    for (var c = 1; c < spec.columns; c++) {
      if (bottoms[c] > end) end = bottoms[c];
    }
    return end - spec.spacing + spec.pad.trail;
  }

  double get end => inRun ? _runEnd() : y;

  double _columnOffset(int column) =>
      spec.pad.start +
      (spec.mirrored ? spec.columns - 1 - column : column) * spec.stride;

  int _columnOf(int index) {
    if (spec.stride <= 0) return 0;
    final p = ((crossOffsets[index] - spec.pad.start) / spec.stride).round();
    return spec.mirrored ? spec.columns - 1 - p : p;
  }

  bool restartsAt(int index) =>
      index == 0 ||
      spansAt(index) ||
      spansAt(index - 1) ||
      (space?[index] ?? 0) != 0 ||
      _sectionBreak(store.index, index);

  void _closeRun() {
    if (inRun) y = _runEnd();
    inRun = false;
  }

  void _openRun() {
    if (!inRun) bottoms.fillRange(0, spec.columns, y + spec.pad.lead);
    inRun = true;
  }

  void _spaceBefore(int index) {
    final gap = space?[index] ?? 0;
    if (gap == 0 && !_sectionBreak(store.index, index)) return;
    _closeRun();
    y += gap;
  }

  void place(int index) {
    if (extentOf case final read?
        when !keepColumns || store.estimatedAt(index)) {
      extents[index] = read(index);
    }
    _spaceBefore(index);
    if (spansAt(index)) {
      _closeRun();
      offsets[index] = y;
      crossOffsets[index] = 0;
      crossExtents[index] = spec.span;
      y += extents[index];
      return;
    }
    _openRun();
    final previous = restartsAt(index) ? 0.0 : offsets[index - 1];
    var column = 0;
    for (var c = 1; c < spec.columns; c++) {
      if (bottoms[c] < bottoms[column]) column = c;
    }
    if (keepColumns && spec.stride > 0 && store.keptRows.contains(index)) {
      final kept = _columnOf(index).clamp(0, spec.columns - 1);
      if (bottoms[kept] >= previous) column = kept;
    }
    offsets[index] = math.max(bottoms[column], previous);
    crossOffsets[index] = _columnOffset(column);
    crossExtents[index] = spec.colWidth;
    bottoms[column] = offsets[index] + extents[index] + spec.spacing;
  }

  void follow(int index) {
    _spaceBefore(index);
    if (spansAt(index)) {
      inRun = false;
      y = offsets[index] + extents[index];
      return;
    }
    _openRun();
    final column = _columnOf(index);
    if (column >= 0 && column < spec.columns) {
      bottoms[column] = offsets[index] + extents[index] + spec.spacing;
    }
  }

  int _stepIn(int index, int column, int step, int limit) {
    var i = index;
    while (true) {
      if (step > 0) {
        i++;
        if (i >= limit || restartsAt(i)) return -1;
      } else {
        if (i <= 0 || restartsAt(i)) return -1;
        i--;
      }
      if (_columnOf(i) == column) return i;
    }
  }

  bool absorb(int j, Map<int, double> changes) {
    final count = store.placedBefore;
    final kept = store.keptRows;
    if (spec.stride <= 0 || j >= count || spansAt(j) || kept.contains(j)) {
      return false;
    }
    final column = _columnOf(j);
    var below = j;
    do {
      below = _stepIn(below, column, 1, count);
    } while (below >= 0 && !kept.contains(below));
    if (below < 0) return false;
    final diff = changes[j]! - extents[j];
    for (final commit in [false, true]) {
      var moved = diff;
      if (commit) {
        offsets[j] -= moved;
        extents[j] += moved;
      }
      var k = j;
      while (moved != 0) {
        k = _stepIn(k, column, -1, 0);
        if (k < 0) return false;
        if (store.estimatedAt(k) && !changes.containsKey(k)) {
          final take = moved > 0 ? math.min(moved, extents[k]) : moved;
          if (commit) extents[k] -= take;
          moved -= take;
        }
        if (commit) offsets[k] -= moved;
      }
      if (commit) {
        store
          ..noteOffsetSlack(diff.abs())
          ..invalidateRangeBounds(k);
      }
    }
    return true;
  }

  _MasonryFlow copy() => _MasonryFlow(
    spec,
    store,
    offsets,
    spansAt,
    space: space,
    extentOf: extentOf,
    keepColumns: keepColumns,
  )..resumeFrom(this);

  void resumeFrom(_MasonryFlow other) {
    y = other.y;
    inRun = other.inRun;
    bottoms.setAll(0, other.bottoms);
  }

  void restoreBefore(int index) {
    if (index == 0 || spansAt(index - 1)) {
      y = index == 0 ? 0 : offsets[index - 1] + extents[index - 1];
      inRun = false;
      return;
    }
    final last = index - 1;
    if (spec.stride <= 0) {
      var start = last;
      while (start > 0 && !restartsAt(start)) {
        start--;
      }
      y =
          offsets[start] -
          (space?[start] ?? 0) -
          (spansAt(start) ? 0 : spec.pad.lead);
      inRun = false;
      for (var i = start; i < index; i++) {
        place(i);
      }
      return;
    }
    inRun = true;
    bottoms.fillRange(0, spec.columns, double.nan);
    var missing = spec.columns;
    for (var i = last; ; i--) {
      final c = _columnOf(i);
      if (c >= 0 && c < spec.columns && bottoms[c].isNaN) {
        bottoms[c] = offsets[i] + extents[i] + spec.spacing;
        if (--missing == 0) return;
      }
      if (restartsAt(i)) {
        for (var k = 0; k < spec.columns; k++) {
          if (bottoms[k].isNaN) bottoms[k] = offsets[i];
        }
        return;
      }
    }
  }
}

/// A line [MzListLayout] paints between consecutive items.
@immutable
class MzSliverDivider {
  /// Creates a divider of [thickness] in [color], inset by [indent] at the
  /// cross-axis start and [endIndent] at the end (logical, so mirrored in
  /// right-to-left lists).
  const MzSliverDivider({
    required this.color,
    this.thickness = 1,
    this.indent = 0,
    this.endIndent = 0,
  }) : assert(
         thickness >= 0 && thickness < _inf,
         'thickness must be finite and >= 0',
       ),
       assert(indent >= 0 && indent < _inf, 'indent must be finite and >= 0'),
       assert(
         endIndent >= 0 && endIndent < _inf,
         'endIndent must be finite and >= 0',
       );

  /// Line colour.
  final Color color;

  /// Main-axis thickness of the line.
  final double thickness;

  /// Gap before the line on the cross axis.
  final double indent;

  /// Gap after the line on the cross axis.
  final double endIndent;

  /// Creates a copy of this divider with the given fields replaced.
  MzSliverDivider copyWith({
    Color? color,
    double? thickness,
    double? indent,
    double? endIndent,
  }) => MzSliverDivider(
    color: color ?? this.color,
    thickness: thickness ?? this.thickness,
    indent: indent ?? this.indent,
    endIndent: endIndent ?? this.endIndent,
  );

  /// Linearly interpolates between two dividers.
  static MzSliverDivider? lerp(
    MzSliverDivider? a,
    MzSliverDivider? b,
    double t,
  ) {
    if (identical(a, b)) return a;
    double side(double? x, double? y) =>
        math.max(0, lerpDouble(x ?? y ?? 0, y ?? x ?? 0, t)!);
    return MzSliverDivider(
      color: Color.lerp(a?.color, b?.color, t) ?? const Color(0x00000000),
      thickness: math.max(
        0,
        lerpDouble(a?.thickness ?? 0, b?.thickness ?? 0, t)!,
      ),
      indent: side(a?.indent, b?.indent),
      endIndent: side(a?.endIndent, b?.endIndent),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MzSliverDivider &&
      other.color == color &&
      other.thickness == thickness &&
      other.indent == indent &&
      other.endIndent == endIndent;

  @override
  int get hashCode => Object.hash(color, thickness, indent, endIndent);

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzSliverDivider')}(color: $color, '
      'thickness: $thickness, indent: $indent, endIndent: $endIndent)';
}

// ============================================================================
// Grid layout — items via SliverGridDelegate; full-width boundaries
// ============================================================================

/// Lays headers, footers and section starts full-width and packs the items
/// between them into a grid defined by a Flutter [SliverGridDelegate].
///
/// Items in the same row share a main-axis offset; their cross-axis
/// position and extent come from the [gridDelegate]'s `SliverGridLayout`.
/// Items are forced to the cell's main-axis extent — they cannot
/// self-size on the main axis. For variable-height grid rows, use a
/// custom [SliverGridDelegate] whose layout returns per-cell
/// `mainAxisExtent`s. Each full-width item restarts the grid on the row
/// after it.
///
/// Flutter's precedent: [SliverGrid] takes any [SliverGridDelegate] the same
/// way; this layout wraps one rather than defining its own grid contract.
final class MzGridLayout extends MzSliverLayout {
  /// Creates a grid layout whose [gridDelegate] places the items.
  /// [estimatedItemExtent] is the extent assumed for the full-width items
  /// that measure (headers, footers, section starts) before they do, and
  /// [estimatedHeaderExtent] the one for the headers and footers that pin.
  const MzGridLayout({
    required this.gridDelegate,
    super.padding,
    this.estimatedItemExtent,
    this.estimatedHeaderExtent,
  }) : assert(
         estimatedItemExtent == null ||
             (estimatedItemExtent > 0 && estimatedItemExtent < _inf),
         'estimatedItemExtent must be null, or finite and > 0',
       ),
       assert(
         estimatedHeaderExtent == null ||
             (estimatedHeaderExtent > 0 && estimatedHeaderExtent < _inf),
         'estimatedHeaderExtent must be null, or finite and > 0',
       );

  /// A grid with [crossAxisCount] items per row, like [GridView.count]
  /// (a [SliverGridDelegateWithFixedCrossAxisCount]).
  ///
  /// Non-`const` for the same Dart limitation as [GridView.count]; use
  /// `const MzGridLayout(gridDelegate: ...)` for compile-time constants.
  MzGridLayout.count({
    required int crossAxisCount,
    double mainAxisSpacing = 0,
    double crossAxisSpacing = 0,
    double childAspectRatio = 1,
    double? mainAxisExtent,
    EdgeInsetsGeometry padding = EdgeInsets.zero,
    double? estimatedItemExtent,
    double? estimatedHeaderExtent,
  }) : this(
         gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
           crossAxisCount: crossAxisCount,
           mainAxisSpacing: mainAxisSpacing,
           crossAxisSpacing: crossAxisSpacing,
           childAspectRatio: childAspectRatio,
           mainAxisExtent: mainAxisExtent,
         ),
         padding: padding,
         estimatedItemExtent: estimatedItemExtent,
         estimatedHeaderExtent: estimatedHeaderExtent,
       );

  /// A grid with as many items per row as fit [maxCrossAxisExtent], like
  /// [GridView.extent] (a [SliverGridDelegateWithMaxCrossAxisExtent]).
  ///
  /// Non-`const` like [GridView.extent]; use `const MzGridLayout(...)` with a
  /// `const` [gridDelegate] for compile-time constants.
  MzGridLayout.extent({
    required double maxCrossAxisExtent,
    double mainAxisSpacing = 0,
    double crossAxisSpacing = 0,
    double childAspectRatio = 1,
    double? mainAxisExtent,
    EdgeInsetsGeometry padding = EdgeInsets.zero,
    double? estimatedItemExtent,
    double? estimatedHeaderExtent,
  }) : this(
         gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
           maxCrossAxisExtent: maxCrossAxisExtent,
           mainAxisSpacing: mainAxisSpacing,
           crossAxisSpacing: crossAxisSpacing,
           childAspectRatio: childAspectRatio,
           mainAxisExtent: mainAxisExtent,
         ),
         padding: padding,
         estimatedItemExtent: estimatedItemExtent,
         estimatedHeaderExtent: estimatedHeaderExtent,
       );

  /// Flutter's grid spec.
  ///
  /// `SliverGridDelegateWithFixedCrossAxisCount`,
  /// `SliverGridDelegateWithMaxCrossAxisExtent`, or any custom subclass.
  /// Used to compute per-cell positions / sizes within each section.
  final SliverGridDelegate gridDelegate;

  @override
  final double? estimatedItemExtent;

  @override
  final double? estimatedHeaderExtent;

  @override
  bool get itemsHaveRigidMainExtent => true;

  @override
  bool get supportsTwoAxisReorder => true;

  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) => _layOut(constraints, textDirection, items, _store(sink), itemCount);

  double _layOut(
    SliverConstraints constraints,
    TextDirection textDirection,
    MzItemExtentSource items,
    MzItemExtents sink,
    int count, {
    int from = 0,
    double top = 0,
    MzSectionSpace? space,
    bool Function(int index)? sectionBreaksAt,
  }) {
    final pad = _resolvePadding(padding, constraints, textDirection);
    final cross = constraints.crossAxisExtent;
    final inner = (cross - pad.cross).clamp(0.0, cross);
    return (sink.placesFor(count)..layOut(
          items.extentOf,
          _spanTest(items, sink),
          pad: pad,
          // Keep isList == false with [_EmptyCrossGridLayout] when inner
          // collapses to 0 so grid items never fall back to a 0-extent list.
          grid: inner <= 0
              ? const _EmptyCrossGridLayout()
              : gridDelegate.getLayout(
                  constraints.copyWith(crossAxisExtent: inner),
                ),
          sectionBreaksAt: sectionBreaksAt,
          cellCross: inner <= 0 ? 0 : _inf,
          crossExtent: cross,
          space: space,
          start: from,
          top: top,
        ))
        .totalExtent;
  }

  /// Sections restart the grid, so a cell moved across a section header
  /// does not simply take its neighbour's cell: the preview lays out the
  /// reordered sequence.
  @override
  bool get previewsReorder => true;

  @override
  void layoutReorderPreview({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int count,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
    int start = 0,
    MzItemLayoutSink? laidOut,
  }) {
    final store = _store(sink);
    final laid = laidOut == null ? null : _store(laidOut);
    final idx = laid?.index;
    bool breaksAt(int i) =>
        _sectionBreak(idx, i) && !idx!.isBoundary(i) && !idx.isBoundary(i - 1);
    final spansAt = _spanTest(items, store);
    var from = start;
    while (from > 0 && !spansAt(from - 1) && !breaksAt(from)) {
      from--;
    }
    final top = from == 0
        ? 0.0
        : spansAt(from - 1)
        ? laid!.offsetAt(from - 1) + laid.extentAt(from - 1)
        : laid!.offsetAt(from) -
              (spansAt(from)
                  ? 0.0
                  : _resolvePadding(padding, constraints, textDirection).lead) -
              (laid.spaceForLayout?[from] ?? 0.0);
    _layOut(
      constraints,
      textDirection,
      items,
      store,
      count,
      space: store.spaceForLayout ?? laid?.spaceForLayout,
      sectionBreaksAt: idx == null ? null : breaksAt,
      from: from,
      top: top,
    );
  }

  @override
  bool shouldRelayout(MzGridLayout oldLayout) =>
      padding != oldLayout.padding ||
      estimatedItemExtent != oldLayout.estimatedItemExtent ||
      estimatedHeaderExtent != oldLayout.estimatedHeaderExtent ||
      gridDelegate.runtimeType != oldLayout.gridDelegate.runtimeType ||
      gridDelegate.shouldRelayout(oldLayout.gridDelegate);

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzGridLayout')}('
      'gridDelegate: $gridDelegate, padding: $padding, '
      'estimatedItemExtent: $estimatedItemExtent, '
      'estimatedHeaderExtent: $estimatedHeaderExtent)';
}

/// Placeholder [SliverGridLayout] used when `crossAxisExtent <= padding.cross`
/// so `MzItemPlaces` keeps `isList == false` without dividing by zero or
/// collapsing grid cells into a 0-extent list.
final class _EmptyCrossGridLayout extends SliverGridLayout {
  const _EmptyCrossGridLayout();
  static const _zero = SliverGridGeometry(
    scrollOffset: 0,
    crossAxisOffset: 0,
    mainAxisExtent: 0,
    crossAxisExtent: 0,
  );
  @override
  double computeMaxScrollOffset(int childCount) => 0;
  @override
  SliverGridGeometry getGeometryForChildIndex(int index) => _zero;
  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) => -1;
  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) => 0;
}
