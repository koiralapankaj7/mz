/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/widgets/section_decoration.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart' show MzSectionSpace;
import 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';
import 'package:mz_slivers/src/layout/item_places.dart' show MzAxisPadding;

const double _inf = double.infinity;

// ============================================================================
// MzSliverLayout — layout strategy
// ============================================================================

/// Read-only source of item extents, kinds, and section spacing queried by an
/// [MzSliverLayout].
///
/// Supplied by the render object to [MzSliverLayout.computeLayout] and
/// [MzSliverLayout.applyExtentChanges] so layouts query per-item geometry in
/// `O(1)` without coupling to measurement caches or the compiled item index.
///
/// The renderer provides the canonical implementation; custom implementations
/// are primarily useful for driving a layout directly in unit tests.
///
/// See also:
///
/// * [MzSliverLayout.computeLayout], which reads item extents from this
///   source.
/// * [MzItemLayoutSink], where layouts write computed item geometry.
abstract class MzItemExtentSource {
  /// Creates an [MzItemExtentSource] for const subclasses.
  const MzItemExtentSource();

  /// Returns the best-known main-axis extent for item [index] following the
  /// precedence documented on [MzSliverLayout.itemExtent].
  ///
  /// For non-pinning items and scrolling headers, prefers
  /// [MzSliverLayout.itemExtent], then [MzSliverChildDelegate.extentOf], then
  /// measured extent, then the running measured average, then
  /// [MzSliverLayout.estimatedItemExtent] (or
  /// [MzSliverLayout.estimatedHeaderExtent] for scrolling headers), falling
  /// back to `0.0`.
  ///
  /// For pinned headers and footers, prefers [MzSliverChildDelegate.extentOf],
  /// then measured extent, then the running average of measured pinned items,
  /// then [MzSliverLayout.estimatedHeaderExtent], then measured item average,
  /// then [MzSliverLayout.estimatedItemExtent], falling back to `0.0`.
  double extentOf(int index);

  /// Returns the [MzSliverItemKind] of item [index].
  ///
  /// Pinned headers and footers pin to viewport edges; [MzGridLayout] and
  /// [MzMasonryLayout] span all headers and footers across the full cross
  /// axis.
  MzSliverItemKind kindOf(int index);

  /// Returns empty main-axis space to insert immediately before item [index],
  /// or after the final item when [index] equals the item count.
  ///
  /// Defaults to `0.0` when [MzSliver.sectionSpacing] is unset.
  double spaceBefore(int index) => 0;
}

/// Painting context passed to [MzSliverLayout.paint] for layout-owned
/// decorations such as dividers.
///
/// Exposes the sliver's [Canvas], [SliverConstraints], and laid-out item
/// positions without allocating. Every member except [paintedItems]
/// (`O(painted)`) runs in `O(1)`.
///
/// See also:
///
/// * [MzSliverLayout.paint], which receives this context.
/// * [MzListLayout.divider], a built-in layout decoration painted through this
///   interface.
abstract interface class MzSliverPaintContext {
  /// The [Canvas] on which the sliver paints.
  Canvas get canvas;

  /// The [SliverConstraints] active during this paint pass.
  SliverConstraints get constraints;

  /// The total number of items in the sliver.
  int get itemCount;

  /// The item indices currently laid out for this paint pass, including pinned
  /// headers and footers, in unspecified order.
  List<int> get paintedItems;

  /// Returns whether item [index] is a pinned header or pinned footer.
  bool pinsAt(int index);

  /// Returns the painted main-axis trailing edge of item [index] (from
  /// [paintedItems]) in scroll offsets from the sliver's start, including any
  /// active reorder drag displacement.
  double paintedEndOf(int index);

  /// Fills the span from [start] to [end] on the main axis (in scroll offsets
  /// from the sliver's start) and from [crossStart] to [crossEnd] on the cross
  /// axis (mirrored in right-to-left cross axes) with [color], clipped to the
  /// sliver's painted bounds.
  void fillSpan(
    double start,
    double end,
    double crossStart,
    double crossEnd,
    Color color,
  );
}

/// Package-internal extension to [MzSliverPaintContext] used by built-in
/// layouts to honor non-pinning section boundaries, section spacing, layout
/// padding, and section decoration clipping.
@internal
abstract interface class MzInternalPaintContext
    implements MzSliverPaintContext {
  /// The ambient [TextDirection] of the sliver.
  TextDirection get textDirection;

  /// Returns whether a divider after [index] borders a header or footer
  /// (pinned or scrolling) or crosses a section spacing gap.
  bool isDividerBoundary(int index);

  /// Fills a span like [fillSpan], clipped to the enclosing rounded section
  /// decoration card when [item] sits inside one.
  void fillItemSpan(
    int item,
    double start,
    double end,
    double crossStart,
    double crossEnd,
    Color color,
  );
}

// Returns a predicate identifying items that span the full cross axis of a
// grid or masonry layout and terminate the preceding run of cells.
bool Function(int index) _spanTest(
  MzItemExtentSource items,
  MzItemExtents sink,
) => switch (sink.index) {
  null => (i) => !items.kindOf(i).isItem,
  final idx when !idx.hasLooseSections => (i) => idx.flagsAt(i) != 0,
  final idx => idx.isBoundary,
};

// Returns the concrete MzItemExtents backing sink.
MzItemExtents _store(MzItemLayoutSink sink) => sink as MzItemExtents;

// Ensures scratch preview storage holds at least count items with geometric
// growth to minimize reallocations during drags; the first preserve stay.
void _reservePreview(MzItemExtents sink, int count, {int preserve = 0}) {
  if (sink.extents.length < count) {
    sink.ensureSized(2 * count, preserve: preserve);
  }
}

// Resolves padding like RenderSliverPadding onto main and cross axes.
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

/// Base strategy that computes item geometry for an [MzSliver].
///
/// Built-in subclasses cover common layouts:
///
/// * [MzListLayout]: one full-width item per row with optional spacing and
///   painted [MzSliverDivider]s.
/// * [MzGridLayout]: items packed into a [SliverGridDelegate] grid with
///   full-width headers and footers.
/// * [MzMasonryLayout]: staggered columns placing each item into the shortest
///   column.
///
/// Custom layouts extend [MzSliverLayout] and override [computeLayout] (and
/// optionally [applyExtentChanges], [shouldRelayout], [shouldRepaint], and
/// [paint]). Like [SliverGridDelegate], layouts are immutable value objects;
/// swapping layouts while keeping a stable [MzSliverChildDelegate] re-runs
/// layout without re-indexing or remounting items.
///
/// See also:
///
/// * [MzSliver.layout], which installs a layout strategy on an [MzSliver].
/// * [MzListLayout], [MzGridLayout], and [MzMasonryLayout], the built-in
///   implementations.
@immutable
abstract class MzSliverLayout {
  /// Creates an [MzSliverLayout] with outer [padding].
  ///
  /// [padding] defaults to [EdgeInsets.zero].
  const MzSliverLayout({this.padding = EdgeInsets.zero});

  /// The padding applied around each maximal run of non-pinning items.
  ///
  /// Resolved like [SliverPadding.padding] using the ambient [TextDirection]
  /// and scroll axis direction. Pinned headers and footers remain flush at the
  /// full cross-axis extent. Defaults to [EdgeInsets.zero].
  final EdgeInsetsGeometry padding;

  /// The assumed main-axis extent for unmeasured items before any measured
  /// item establishes a running average, or `null` to measure one sample item
  /// before the first layout.
  ///
  /// Defaults to `null`.
  double? get estimatedItemExtent => null;

  /// The layout-forced main-axis extent applied to every non-pinning row
  /// (plain items and scrolling headers), or `null` to defer to the delegate.
  ///
  /// Precedence for resolving a row's main-axis extent:
  ///
  /// 1. This layout's [itemExtent] (for non-pinning rows).
  /// 2. The delegate's declared extent ([MzSliverChildDelegate.extentOf]).
  /// 3. The row's measured extent, estimated before measurement from the
  ///    running measured average, or [estimatedItemExtent] /
  ///    [estimatedHeaderExtent].
  ///
  /// Pinned headers and footers ignore this property. Defaults to `null`.
  double? get itemExtent => null;

  /// The assumed main-axis extent for unmeasured headers and pinned footers
  /// before any measured header or footer establishes a running average, or
  /// `null` to measure one sample before the first layout.
  ///
  /// Defaults to `null`.
  double? get estimatedHeaderExtent => null;

  /// Whether items receive tight layout-imposed main-axis constraints (as in
  /// [MzGridLayout]) rather than self-sizing on the main axis.
  ///
  /// Defaults to `false`.
  bool get itemsHaveRigidMainExtent => false;

  /// Whether all items share at most two cross-axis configurations (one for
  /// regular items and one for full-width pinned items).
  ///
  /// When `true`, the renderer stores those two configurations as scalars and
  /// frees the per-item `crossOffsets` and `crossExtents` arrays after
  /// [computeLayout]. Defaults to `false`.
  bool get itemsHaveUniformCrossAxis => false;

  /// Whether this layout arranges items across two axes (such as grids and
  /// masonry).
  ///
  /// When `true`, drag reorder lets the proxy follow the pointer in both axes,
  /// resolves drop targets by rectangle containment, and skips 1-D neighbor
  /// displacement. Defaults to `false`.
  bool get supportsTwoAxisReorder => false;

  /// Whether item trailing edges (`naturalOffsets[i] + extents[i]`) are
  /// monotonically non-decreasing with index, enabling direct binary search of
  /// the visible range.
  ///
  /// Layouts where a later item can end before an earlier one (such as
  /// [MzMasonryLayout]) return `false` so the renderer bounds searches with a
  /// running maximum of item ends. Defaults to `true`.
  bool get offsetsMonotonic => true;

  /// Computes per-item offsets and sizes for [itemCount] items into [sink] and
  /// returns the total scroll extent.
  ///
  /// Called when the item list, cross-axis extent, [textDirection], or layout
  /// strategy changes. Steady-state measurement updates go through
  /// [applyExtentChanges] instead. The returned total extent includes trailing
  /// padding and spacing (analogous to
  /// [SliverGridLayout.computeMaxScrollOffset]) and is stored in
  /// [MzItemLayoutSink.totalExtent].
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  });

  /// Applies a batch of measured main-axis [extents] (keyed by item index) to
  /// the layout stored in [sink].
  ///
  /// The default implementation updates the changed extents and lazily shifts
  /// subsequent offsets, which is valid for any layout whose
  /// [MzItemLayoutSink.naturalOffsets] are monotonically non-decreasing with
  /// contiguous item ends (such as [MzListLayout] and [MzGridLayout]).
  /// [MzMasonryLayout] overrides this method to reflow affected columns.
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
  // How a drag previews a move (MzSliver.reorder). Defaults suit 1-D layouts
  // where items shift into adjacent slots.

  /// Whether moving an item reflows subsequent items across columns (as in
  /// [MzMasonryLayout]) rather than shifting items into adjacent slots.
  ///
  /// Defaults to `false`.
  bool get reflowsOnReorder => false;

  /// Whether reorder previews recompute geometry via [layoutReorderPreview]
  /// (as in masonry and sectioned grids) rather than shifting adjacent slots.
  ///
  /// Defaults to [reflowsOnReorder].
  bool get previewsReorder => reflowsOnReorder;

  /// Lays out the first [count] items of a reordered preview sequence into
  /// scratch storage [sink] when [previewsReorder] is `true`.
  ///
  /// When [start] is positive, the first [start] items match the current
  /// layout stored in [laidOut], allowing the layout to resume from [start]
  /// without recomputing earlier items. The default implementation is a no-op.
  void layoutReorderPreview({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int count,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
    int start = 0,
    MzItemLayoutSink? laidOut,
  }) {}

  /// Returns whether this layout produces different item geometry than
  /// [oldLayout], requiring [computeLayout] to run again.
  ///
  /// Called only when [oldLayout] has the same [runtimeType]; a layout of a
  /// different type always triggers relayout. Subclasses should compare every
  /// field affecting item geometry.
  ///
  /// See also:
  ///
  /// * [SliverGridDelegate.shouldRelayout], the equivalent contract for grids.
  bool shouldRelayout(covariant MzSliverLayout oldLayout);

  /// Returns whether this layout paints differently than [oldLayout] while
  /// keeping identical geometry, requiring a repaint without relayout.
  ///
  /// Called only when [shouldRelayout] returned `false`. Defaults to `false`;
  /// [MzListLayout] overrides this when [MzListLayout.divider] changes.
  ///
  /// See also:
  ///
  /// * [CustomPainter.shouldRepaint], the equivalent contract for painters.
  bool shouldRepaint(covariant MzSliverLayout oldLayout) => false;

  /// Paints layout-owned decorations over scrolling rows and below pinned
  /// headers and footers using [context].
  ///
  /// [MzListLayout] overrides this to paint [MzListLayout.divider]. The
  /// default implementation paints nothing.
  void paint(MzSliverPaintContext context) {}

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzSliverLayout')}(padding: $padding)';
}

// ============================================================================
// List layout — one item per row, full-width
// ============================================================================

/// A full-width linear layout placing one item per row in an [MzSliver].
///
/// Pinned headers and footers remain flush across the full cross-axis extent,
/// while regular items and scrolling headers are inset by [padding], separated
/// by [spacing], and optionally divided by a painted [divider].
///
/// ```dart
/// const layout = MzListLayout(
///   spacing: 8,
///   padding: EdgeInsets.symmetric(horizontal: 16),
///   divider: MzSliverDivider(color: Color(0xFFE2E8F0)),
/// );
/// ```
///
/// See also:
///
/// * [MzGridLayout], for uniform multi-column grids.
/// * [MzMasonryLayout], for variable-height staggered columns.
final class MzListLayout extends MzSliverLayout {
  /// Creates an [MzListLayout] with optional [spacing], [padding], [divider],
  /// [itemExtent], and initial extent estimates.
  ///
  /// [spacing] defaults to `0.0` and must be finite and non-negative. When
  /// non-`null`, [itemExtent] must be finite and non-negative, and
  /// [estimatedItemExtent] and [estimatedHeaderExtent] must be finite and
  /// strictly positive.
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

  /// The painted line drawn between consecutive items, centered within the
  /// [spacing] gap, or `null` for no divider.
  ///
  /// Omitted next to headers, footers, and section spacing gaps. Changing only
  /// [divider] repaints without relayout.
  final MzSliverDivider? divider;

  /// The main-axis gap in logical pixels inserted between two consecutive
  /// non-pinning items.
  ///
  /// Defaults to `0.0`. Headers and footers stay flush against adjacent items.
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
/// * [MzMasonryGridDelegateWithFixedCrossAxisCount], for a fixed column count.
/// * [MzMasonryGridDelegateWithMaxCrossAxisExtent], for responsive columns up
///   to a maximum width.
@immutable
abstract class MzMasonryGridDelegate {
  /// Creates an [MzMasonryGridDelegate] for const subclasses.
  const MzMasonryGridDelegate();

  /// Returns the number of columns (at least `1`) for [constraints] with
  /// [crossAxisSpacing] between columns.
  int getCrossAxisCount(SliverConstraints constraints, double crossAxisSpacing);

  /// Returns whether this delegate may produce a different column count than
  /// [oldDelegate] for identical constraints.
  ///
  /// Called only when [oldDelegate] has the same [runtimeType].
  bool shouldRelayout(covariant MzMasonryGridDelegate oldDelegate);
}

/// An [MzMasonryGridDelegate] with a fixed number of columns, analogous to
/// [SliverGridDelegateWithFixedCrossAxisCount].
class MzMasonryGridDelegateWithFixedCrossAxisCount
    extends MzMasonryGridDelegate {
  /// Creates an [MzMasonryGridDelegateWithFixedCrossAxisCount] with
  /// [crossAxisCount] columns.
  ///
  /// [crossAxisCount] must be strictly positive.
  const MzMasonryGridDelegateWithFixedCrossAxisCount({
    required this.crossAxisCount,
  }) : assert(crossAxisCount > 0, 'crossAxisCount must be > 0');

  /// The fixed number of columns in the masonry layout.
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

/// An [MzMasonryGridDelegate] creating as many columns as fit within
/// [maxCrossAxisExtent], analogous to
/// [SliverGridDelegateWithMaxCrossAxisExtent].
///
/// Computes `max(1, ceil(crossAxisExtent / (maxCrossAxisExtent +
/// crossAxisSpacing)))`.
class MzMasonryGridDelegateWithMaxCrossAxisExtent
    extends MzMasonryGridDelegate {
  /// Creates an [MzMasonryGridDelegateWithMaxCrossAxisExtent] with columns at
  /// most [maxCrossAxisExtent] logical pixels wide.
  ///
  /// [maxCrossAxisExtent] must be finite and strictly positive.
  const MzMasonryGridDelegateWithMaxCrossAxisExtent({
    required this.maxCrossAxisExtent,
  }) : assert(
         maxCrossAxisExtent > 0 && maxCrossAxisExtent < _inf,
         'maxCrossAxisExtent must be finite and > 0',
       );

  /// The maximum cross-axis width in logical pixels of each column.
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

/// A staggered multi-column layout where each item keeps its measured
/// main-axis extent and joins the column that currently ends first.
///
/// Headers, footers, and section starts span the full cross axis and start a
/// fresh run of columns. [gridDelegate] determines the column count from
/// [SliverConstraints].
///
/// Unmeasured items use the running measured average or [estimatedItemExtent]
/// until measured. An item appended or changed below others leaves them where
/// they are, and the items laid out keep their columns as those above them are
/// measured ([applyExtentChanges]). During drag
/// reorder, following tiles reflow smoothly to preview the hovered drop
/// position, laid out as the drop leaves them.
///
/// ```dart
/// final layout = MzMasonryLayout.count(
///   crossAxisCount: 3,
///   mainAxisSpacing: 8,
///   crossAxisSpacing: 8,
/// );
/// ```
///
/// See also:
///
/// * [MzGridLayout], for uniform grid rows driven by [SliverGridDelegate].
/// * [MzMasonryGridDelegate], which computes column counts for this layout.
final class MzMasonryLayout extends MzSliverLayout {
  /// Creates an [MzMasonryLayout] whose columns are sized by [gridDelegate].
  ///
  /// [mainAxisSpacing] and [crossAxisSpacing] default to `0.0` and must be
  /// finite and non-negative. [estimatedItemExtent] defaults to `100.0` and
  /// must be finite and strictly positive. When non-`null`,
  /// [estimatedHeaderExtent] must be finite and strictly positive.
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

  /// Creates an [MzMasonryLayout] with a fixed [crossAxisCount] via
  /// [MzMasonryGridDelegateWithFixedCrossAxisCount].
  ///
  /// Non-`const` for the same reason as [GridView.count]; [MzMasonryLayout.new]
  /// with a `const` [gridDelegate] supports compile-time constants.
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

  /// Creates an [MzMasonryLayout] with columns at most [maxCrossAxisExtent]
  /// wide via [MzMasonryGridDelegateWithMaxCrossAxisExtent].
  ///
  /// Non-`const` like [GridView.extent]; [MzMasonryLayout.new] with a `const`
  /// [gridDelegate] supports compile-time constants.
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

  /// The delegate computing the number of masonry columns from constraints.
  final MzMasonryGridDelegate gridDelegate;

  /// The main-axis gap in logical pixels between stacked items in a column.
  ///
  /// Defaults to `0.0`.
  final double mainAxisSpacing;

  /// The cross-axis gap in logical pixels between adjacent columns.
  ///
  /// Defaults to `0.0`.
  final double crossAxisSpacing;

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

  // A flow over [sink] for one layout pass.
  _MasonryFlow _flowFor(
    SliverConstraints constraints,
    TextDirection textDirection,
    MzItemExtents sink,
    bool Function(int index) spansAt, {
    required double Function(int index) extentOf,
    MzSectionSpace? space,
    Float64List? offsets,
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
      offsets ?? sink.offsetStore,
      spansAt,
      space: space,
      extentOf: extentOf,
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
    _reservePreview(store, count, preserve: sink == laidOut ? start : 0);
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
      extentOf: items.extentOf,
    );
    if (sink == laidOut) {
      flow.restoreBefore(start);
    } else if (start > 0) {
      final source = _store(laidOut!);
      // Place only through [start - 1] so a deferred masonry layout does not
      // settle all N items via [source.naturalOffsets] on every drag move.
      final srcOffsets = (source..placeThrough(start - 1)).deferred != null
          ? source.offsetStore
          : source.naturalOffsets;
      // Reuse [flow.spec] so we don't recompute padding or column count.
      final before = _MasonryFlow(
        flow.spec,
        source,
        srcOffsets,
        spansAt,
        space: laidOutSpace,
        extentOf: items.extentOf,
      );
      // The items the columns end with stay readable in [sink], to resume a
      // later preview from it.
      store.heldFrom = before.restoreBefore(start);
      flow
        ..copyPlaces(before, store.heldFrom, start)
        ..resumeFrom(before);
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
    final store = _store(sink);
    final kept = store.keptRows;
    // A new estimate moves the tiles after those on screen only; else the
    // tiles before the first change stay, so an edit moves none before it.
    final flow = _flowFor(
      constraints,
      textDirection,
      store,
      _spanTest(items, store),
      space: store.spaceForLayout,
      extentOf: items.extentOf,
    );
    final from = kept.isEmpty
        ? store.standingBefore(flow.spec, itemCount, items.extentOf)
        : kept.reduce(math.max) + 1;
    // The tiles before those of one extent are all placed, so that the total
    // is exact: how far the rest reach follows from their number.
    final end = flow.spec.stride > 0
        ? math.max(from, store.uniformFrom(itemCount))
        : itemCount;
    store.ensureSized(itemCount, capacity: end, preserve: from);
    flow
      ..syncBuffers()
      ..restoreBefore(from)
      ..placeAll(from, end);
    store.notePlacement(flow.spec, end);
    final placement = _MasonryPlacement(flow, store, itemCount);
    store.defer(placement, end);
    placement.settleTotal(end);
    return store.totalExtent;
  }

  /// Applies measured tile extents; the tiles laid out before keep their
  /// columns.
  ///
  /// A tile measured above those joins the column that starts lowest there,
  /// and the estimated tiles above it take up its extent, so that the tiles
  /// below stay where they are. What a column has no estimates left for moves
  /// every column alike, which a scroll correction makes up for as in a list.
  /// Only where all estimates above are used up, at the start of a run of
  /// columns or below tiles measured earlier, do the tiles laid out move
  /// against each other: by as much as the ends that meet there lie apart, less
  /// than two tiles.
  ///
  /// The tiles after one laid out before that changed, and after all of those,
  /// flow anew: the columns of a run end within a tile of each other. Where the
  /// last tiles of a run keep their columns, they can end further apart, and
  /// one be empty across the view: by less than two tiles as the view scrolls,
  /// by more as tiles above are inserted or change their extents too, which
  /// adds up. The run evens out as its last tiles flow anew.
  @override
  void applyExtentChanges({
    required Map<int, double> extents,
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    if (itemCount == 0) return;
    final store = _store(sink);
    final changed = [
      for (final MapEntry(key: i, value: extent) in extents.entries)
        if (extent != store.extentAt(i)) i,
    ]..sort();
    if (changed.isEmpty) return;
    final after = changed.last + 1;
    store.placeThrough(after - 1);
    final placed = store.placedBefore;
    final placement = switch (store.deferred) {
      final _MasonryPlacement p => p,
      _ => _MasonryPlacement(
        _flowFor(
          constraints,
          textDirection,
          store,
          _spanTest(items, store),
          space: store.spaceForLayout,
          offsets: store.offsetStore,
          extentOf: items.extentOf,
        ),
        store,
        itemCount,
      ),
    };
    var next = placement.next..syncBuffers();
    placement.stale?.syncBuffers();
    final fit = placement.fit = next.fitAbove(changed, extents);
    if (fit.still) {
      next = next.copy();
    } else if (after < placed && next.spec.stride > 0) {
      placement.restartAt(after, placed);
      store.defer(placement, after);
    }
    final first = fit.extents.keys.reduce(math.min);
    final end = fit.still ? after : store.placedBefore;
    next
      ..restoreBefore(first)
      ..apply(fit)
      ..placeAll(first, end, again: true, fit: fit);
    store
      ..invalidateRangeBounds(first)
      ..noteMoved(end - first);
    if (fit.still) {
      if (end < placed) next.noteSlackAt(store.offsetAt(end));
      return;
    }
    store.notePlacement(next.spec, end);
    placement.settleTotal(end);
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

// The items of an [MzMasonryLayout] past those placed so far.
//
// Items never placed share the extent of their kind: how far they reach
// follows from their number. Items placed before a measurement moved them
// (`stale`) keep their old places until they are read, and the total moves
// with the end of the columns.
final class _MasonryPlacement extends MzDeferredPlacement {
  _MasonryPlacement(this.next, this.sink, this.itemCount);

  final _MasonryFlow next;
  final MzItemExtents sink;
  final int itemCount;

  // How the last tiles measured fit in.
  _MasonryFit? fit;

  @override
  double get nextStart => next.inRun ? next.bottoms.reduce(math.min) : next.y;

  // The flow the items `[placed, _staleEnd)` were placed by, and the total
  // extent it had.
  _MasonryFlow? stale;
  double _staleTotal = 0;
  int _staleEnd = 0;

  // Saved [stale] states at earlier placement frontiers (strictly decreasing
  // `at`, all `> placed`), capped at [_kMaxFrontiers] by merging adjacent
  // frontiers so memory stays O(1) while keeping [_staleTotal] exact.
  final List<_Frontier> _frontiers = [];
  static const int _kMaxFrontiers = 64;

  /// Leaves the items from [index] on for later, those before [placed] being
  /// placed.
  void restartAt(int index, int placed) {
    if (stale case final s?) {
      var cursor = placed;
      while (_frontiers.length >= _kMaxFrontiers) {
        final target = _frontiers.last.$1;
        place(cursor, target);
        cursor = target;
      }
      _frontiers.add((
        cursor,
        s.y,
        s.inRun,
        Float64List.fromList(s.bottoms),
        _staleTotal,
      ));
    } else {
      _staleEnd = placed;
    }
    _staleTotal = sink.totalExtent;
    stale = next.copy()..restoreBefore(index);
  }

  @override
  void place(int from, int to) {
    next.syncBuffers();
    stale?.syncBuffers();
    for (var i = from; i < to;) {
      final again = i < _staleEnd;
      var end = again ? math.min(to, _staleEnd) : to;
      if (_frontiers.lastOrNull case (final at, _, _, _, _)?) {
        end = math.min(end, at);
      }
      stale?.restoreBefore(end, from: i);
      next.placeAll(i, end, again: again, fit: fit);
      _reached(end);
      i = end;
    }
    sink.notePlacement(next.spec, to);
    settleTotal(to);
  }

  // Items before [placed] are placed: the older places start there, or end.
  void _reached(int placed) {
    if (placed >= _staleEnd) stale = null;
    while (_frontiers.isNotEmpty && _frontiers.last.$1 == placed) {
      final (_, y, inRun, bottoms, total) = _frontiers.removeLast();
      stale
        ?..y = y
        ..inRun = inRun
        ..bottoms.setAll(0, bottoms);
      _staleTotal = total;
    }
  }

  void settleTotal(int placed) {
    sink.totalExtent = switch (stale) {
      _ when placed == itemCount => next.end + (next.space?[itemCount] ?? 0),
      final s? => math.max(0, _staleTotal + _deltaFrom(s, placed)),
      _ => _endAfter(placed),
    };
  }

  double _deltaFrom(_MasonryFlow s, int placed) {
    if (!next.inRun || !s.inRun || next.restartsAt(placed)) {
      return next.end - s.end;
    }
    var sum = 0.0;
    for (var c = 0; c < next.bottoms.length; c++) {
      sum += next.bottoms[c] - s.bottoms[c];
    }
    return sum / next.bottoms.length;
  }

  // The first run of columns or spanning item past the items placed, once
  // asked for, and the extent of the sliver from there on.
  int _laterStart = -1;
  double _later = 0;

  // The total extent when the items from [placed] on share the extent of
  // their kind: as [_MasonryFlow.place] would place them, by the run.
  double _endAfter(int placed) {
    if (_laterStart < 0) {
      _laterStart = next.restartsAt(placed) ? placed : next.runEnd(placed);
      _later = next.space?[itemCount] ?? 0;
      for (var i = _laterStart; i < itemCount;) {
        final (extent, end) = next.runAt(i);
        _later += extent;
        i = end;
      }
    }
    while (_laterStart < placed) {
      final (extent, end) = next.runAt(_laterStart);
      _later -= extent;
      _laterStart = end;
    }
    final run = _laterStart - placed;
    return _later + (run == 0 ? next.end : next.endWith(run, placed));
  }
}

// How the tiles measured above the kept ones fit in there
// ([_MasonryFlow.fitAbove]).
final class _MasonryFit {
  _MasonryFit(this.extents);

  // The extents of the tiles measured, and of the estimates that make room.
  final Map<int, double> extents;

  // The columns of the tiles measured above.
  final Map<int, int> columns = {};

  // The tiles `[start, end)` keep their columns.
  int start = 0;
  int end = 0;

  // Whether every tile after those measured stays where it is.
  bool still = false;

  bool keeps(int index) => index >= start && index < end;
}

// Geometry spec shared by a [_MasonryFlow] and its copies.
typedef _MasonrySpec = ({
  int columns,
  double spacing,
  double colWidth,
  double stride,
  bool mirrored,
  MzAxisPadding pad,
  double span,
});

// The column flow of [MzMasonryLayout] over a sink: places items one by
// one from the extents in the sink, keeping each column's end.
final class _MasonryFlow {
  _MasonryFlow(
    this.spec,
    this.store,
    this.offsets,
    this.spansAt, {
    required this.extentOf,
    this.space,
  }) : extents = store.extentStore,
       crossOffsets = store.crossOffsetStore,
       crossExtents = store.crossExtentStore,
       bottoms = Float64List(spec.columns),
       columnOffsets = Float64List.fromList([
         for (var c = 0; c < spec.columns; c++)
           spec.pad.start +
               (spec.mirrored ? spec.columns - 1 - c : c) * spec.stride,
       ]);

  final _MasonrySpec spec;
  final MzItemExtents store;
  Float64List offsets;
  final bool Function(int index) spansAt;
  final MzSectionSpace? space;
  final double Function(int index) extentOf;
  Float64List extents;
  Float64List crossOffsets;
  Float64List crossExtents;
  final Float64List bottoms;

  /// Where each column starts.
  final Float64List columnOffsets;
  double y = 0;
  bool inRun = false;

  void syncBuffers() {
    offsets = store.offsetStore;
    extents = store.extentStore;
    crossOffsets = store.crossOffsetStore;
    crossExtents = store.crossExtentStore;
  }

  double _endOf(double bottom) => bottom - spec.spacing + spec.pad.trail;

  /// The item that ends the run of columns item [index] is in: the first
  /// after it that starts anew ([restartsAt]).
  int runEnd(int index) {
    final n = store.length;
    var end = index;
    do {
      final segment = store.index?.segmentEndAfter(end) ?? end + 1;
      end = space == null ? segment : math.min(segment, space!.after(end));
    } while (end < n && !restartsAt(end));
    return math.min(end, n);
  }

  /// The extent, space before it included, of the run of columns or the
  /// spanning item that starts at [index] when its items share one extent,
  /// and the item after it.
  (double, int) runAt(int index) {
    final gap = space?[index] ?? 0;
    final extent = extentOf(index);
    if (spansAt(index)) return (gap + extent, index + 1);
    final end = runEnd(index);
    final rows = (end - index + spec.columns - 1) ~/ spec.columns;
    final bottom = spec.pad.lead + rows * (extent + spec.spacing);
    return (gap + _endOf(bottom), end);
  }

  /// Where the open run ends with [count] more items of item [index]'s
  /// extent.
  double endWith(int count, int index) {
    final step = extentOf(index) + spec.spacing;
    final bottom = bottoms.reduce(math.max);
    if (step <= 0) return _endOf(bottom);
    var left = count;
    final ends = [
      for (final b in bottoms)
        () {
          final rows = (bottom - b) ~/ step;
          left -= rows;
          return b + rows * step;
        }(),
    ]..sort();
    // All of them fit beside the longest column.
    if (left <= 0) return _endOf(bottom);
    final last = (left - 1) % spec.columns;
    final rows = (left - 1) ~/ spec.columns + 1;
    return _endOf(
      math.max(bottom + (rows - 1) * step, ends[last] + rows * step),
    );
  }

  double get end => inRun ? _endOf(bottoms.reduce(math.max)) : y;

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
      store.breaksAt(index);

  void _closeRun() {
    y = end;
    inRun = false;
  }

  void _openRun() {
    if (!inRun) bottoms.fillRange(0, spec.columns, y + spec.pad.lead);
    inRun = true;
  }

  void _spaceBefore(int index) {
    final gap = space?[index] ?? 0;
    if (gap == 0 && !store.breaksAt(index)) return;
    _closeRun();
    y += gap;
  }

  /// Places the items `[from, to)` one by one, each as [place] does.
  ///
  /// What only the first item of a run of columns can change is asked once a
  /// run: a jump far into a long list places every tile on the way.
  void placeAll(int from, int to, {bool again = false, _MasonryFit? fit}) {
    for (var i = from; i < to;) {
      place(i, again: again, stay: fit?.keeps(i) ?? false);
      final end = inRun && store.index != null
          ? math.min(to, runEnd(i))
          : i + 1;
      for (i++; i < end; i++) {
        _takeExtent(i, again: again);
        _join(i, offsets[i - 1], stay: fit?.keeps(i) ?? false);
      }
    }
  }

  /// Places item [index] after those before it, at its extent; [again], one not
  /// measured keeps the extent it was placed by. One to [stay] keeps its
  /// column, any other joins the one that ends first.
  void place(int index, {bool again = false, bool stay = false}) {
    _takeExtent(index, again: again);
    _spaceBefore(index);
    if (spansAt(index)) {
      _closeRun();
      offsets[index] = y;
      crossOffsets[index] = 0;
      crossExtents[index] = spec.span;
      y += extents[index];
      return;
    }
    final previous = inRun ? offsets[index - 1] : 0.0;
    _openRun();
    _join(index, previous, stay: stay);
  }

  void _takeExtent(int index, {required bool again}) {
    if (!again || !store.estimatedAt(index)) {
      extents[index] = extentOf(index);
    }
  }

  // Puts item [index] under its column; the item before it starts at
  // [previous].
  void _join(int index, double previous, {required bool stay}) {
    var column = stay ? _columnOf(index) : 0;
    for (var c = 1; !stay && c < bottoms.length; c++) {
      if (bottoms[c] < bottoms[column]) column = c;
    }
    final top = bottoms[column];
    if (top < previous) noteSlackAt(top);
    offsets[index] = top;
    crossOffsets[index] = columnOffsets[column];
    crossExtents[index] = spec.colWidth;
    bottoms[column] = top + extents[index] + spec.spacing;
  }

  /// Notes how far above the tiles placed so far one that starts at [top] may
  /// start.
  void noteSlackAt(double top) =>
      store.noteOffsetSlack(bottoms.reduce(math.max) - top);

  /// How the items [changed] fit in at their new extents ([changes]) while
  /// the kept ones ([MzItemExtents.keptRows]) keep their columns and, where
  /// the estimates above make room, their places.
  _MasonryFit fitAbove(List<int> changed, Map<int, double> changes) {
    final fit = _MasonryFit({for (final i in changed) i: changes[i]!});
    final kept = store.keptRows;
    if (kept.isEmpty || spec.stride <= 0) return fit;
    final first = kept.reduce(math.min);
    final last = kept.reduce(math.max);
    var start = first;
    while (start > changed.first && !restartsAt(start)) {
      start--;
    }
    final end = spansAt(first) ? first : math.min(runEnd(first), last + 1);
    // The first kept tile of each column of the run.
    final floors = List.filled(spec.columns, end);
    for (var i = end - 1; i >= first; i--) {
      if (kept.contains(i)) floors[_columnOf(i)] = i;
    }
    final above = [
      for (final i in changed)
        if (i >= start && i < end && i < floors[_columnOf(i)]) i,
    ];
    fit
      ..start = start
      ..end =
          1 +
          changed.firstWhere(
            (i) => i >= first && i <= last && !above.contains(i),
            orElse: () => last,
          );
    if (above.isEmpty) return fit;
    final lowest = above.last;
    // What is free in each column between the measured tiles above and those
    // below: a tile goes where most is, so that the columns meet evenly.
    final free = (copy()..restoreBefore(lowest + 1)).bottoms;
    final measured = store.lastMeasuredBefore(above.first);
    if (measured >= 0 && runEnd(measured) > above.first) {
      final ends = (copy()..restoreBefore(measured + 1)).bottoms;
      for (var c = 0; c < spec.columns; c++) {
        free[c] -= ends[c];
      }
    }
    // The room each column has to make.
    final room = List<double>.filled(spec.columns, 0);
    // The nearest estimates go one to each column, where most is free first:
    // a column with none closes up, and what was free there is forgotten.
    final top = math.max(measured, above.first - 1 - spec.columns);
    for (var i = lowest; i > top; i--) {
      if (i < above.first && restartsAt(i + 1)) break;
      final from = _columnOf(i);
      final extent = extents[i] + spec.spacing;
      if (i < above.first ? !store.estimatedAt(i) : !above.contains(i)) {
        free[from] -= extent;
        continue;
      }
      var to = from;
      for (var c = 0; c < spec.columns; c++) {
        if (i < floors[c] && free[c] > free[to]) to = c;
      }
      fit.columns[i] = to;
      final now = (fit.extents[i] ??= extents[i]) + spec.spacing;
      fit.start = math.min(fit.start, i);
      free[to] -= i < above.first ? double.infinity : now;
      room[from] -= extent;
      room[to] += now;
    }
    // What one column cannot make moves them all.
    var shift = 0.0;
    for (var c = 0; c < spec.columns; c++) {
      room[c] = _makeRoom(room[c], c, math.min(floors[c], lowest + 1), fit);
      if (room[c].abs() > shift.abs()) shift = room[c];
    }
    for (var c = 0; c < spec.columns && shift != 0; c++) {
      _makeRoom(room[c] - shift, c, math.min(floors[c], lowest + 1), fit);
    }
    return fit..still = shift == 0 && above.length == changed.length;
  }

  // Takes [room] from the estimates of [column] above item [index], the
  // nearest first and all but a pixel of each; returns what they do not have.
  double _makeRoom(double room, int column, int index, _MasonryFit fit) {
    var left = room;
    for (var i = index; left != 0 && !restartsAt(i);) {
      i--;
      if ((fit.columns[i] ?? _columnOf(i)) != column) continue;
      if (!store.estimatedAt(i)) continue;
      final extent = fit.extents[i] ?? extents[i];
      final take = math.min(left, math.max<double>(0, extent - 1));
      fit.extents[i] = extent - take;
      left -= take;
      if (i < fit.start) fit.start = i;
    }
    return left;
  }

  void apply(_MasonryFit fit) {
    fit.extents.forEach((i, extent) => extents[i] = extent);
    fit.columns.forEach((i, c) => crossOffsets[i] = columnOffsets[c]);
  }

  _MasonryFlow copy() => _MasonryFlow(
    spec,
    store,
    offsets,
    spansAt,
    space: space,
    extentOf: extentOf,
  )..resumeFrom(this);

  void resumeFrom(_MasonryFlow other) {
    y = other.y;
    inRun = other.inRun;
    bottoms.setAll(0, other.bottoms);
  }

  /// Copies the places of the items `[from, to)` of [other].
  void copyPlaces(_MasonryFlow other, int from, int to) {
    offsets.setRange(from, to, other.offsets, from);
    extents.setRange(from, to, other.extents, from);
    crossOffsets.setRange(from, to, other.crossOffsets, from);
    crossExtents.setRange(from, to, other.crossExtents, from);
  }

  /// Takes up the flow after the items before [index], and returns the first
  /// of the items it read their places from.
  ///
  /// A flow that stands before item [from] reads none before that: a column
  /// without a tile in `[from, index)` ends where it did.
  int restoreBefore(int index, {int from = 0}) {
    if (index == 0 || spansAt(index - 1)) {
      y = index == 0 ? 0 : offsets[index - 1] + extents[index - 1];
      inRun = false;
      return math.max(0, index - 1);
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
      placeAll(start, index);
      return start;
    }
    inRun = true;
    final before = from > 0 ? Float64List.fromList(bottoms) : null;
    bottoms.fillRange(0, spec.columns, double.nan);
    var missing = spec.columns;
    for (var i = last; ; i--) {
      final c = _columnOf(i);
      if (c >= 0 && c < spec.columns && bottoms[c].isNaN) {
        bottoms[c] = offsets[i] + extents[i] + spec.spacing;
        if (--missing == 0) return i;
      }
      final starts = i == store.heldFrom || restartsAt(i);
      if (starts || i == from) {
        for (var k = 0; k < spec.columns; k++) {
          if (bottoms[k].isNaN) bottoms[k] = starts ? offsets[i] : before![k];
        }
        return i;
      }
    }
  }
}

/// A painted hairline divider drawn between consecutive items by
/// [MzListLayout].
///
/// Painted directly by the sliver without allocating a wrapper widget per row.
///
/// See also:
///
/// * [MzListLayout.divider], which applies this divider to a list layout.
@immutable
class MzSliverDivider {
  /// Creates an [MzSliverDivider] of [thickness] painted in [color], inset by
  /// [indent] at the logical start and [endIndent] at the logical end.
  ///
  /// [thickness] defaults to `1.0`, and [indent] and [endIndent] default to
  /// `0.0`. All three must be finite and non-negative.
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

  /// The fill color of the divider line.
  final Color color;

  /// The main-axis thickness of the divider line in logical pixels.
  ///
  /// Defaults to `1.0`.
  final double thickness;

  /// The leading cross-axis inset in logical pixels (mirrored in right-to-left
  /// layouts).
  ///
  /// Defaults to `0.0`.
  final double indent;

  /// The trailing cross-axis inset in logical pixels (mirrored in
  /// right-to-left layouts).
  ///
  /// Defaults to `0.0`.
  final double endIndent;

  /// Creates a copy of this [MzSliverDivider] with the given fields replaced
  /// by the non-null parameter values.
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

  /// Linearly interpolates between [a] and [b] at factor [t].
  ///
  /// Returns [a] when [a] and [b] are identical (including when both are
  /// `null`).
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

/// A grid layout driven by a Flutter [SliverGridDelegate] with full-width
/// section headers, footers, and section starts.
///
/// Items between full-width boundaries pack into cells sized by
/// [gridDelegate]'s [SliverGridLayout]; each full-width item restarts the grid
/// on a fresh row. Regular cells receive tight main-axis constraints from the
/// grid delegate and cannot self-size (variable-height tiles suit
/// [MzMasonryLayout] or a custom [SliverGridDelegate]).
///
/// ```dart
/// final layout = MzGridLayout.count(
///   crossAxisCount: 3,
///   mainAxisSpacing: 8,
///   crossAxisSpacing: 8,
/// );
/// ```
///
/// See also:
///
/// * [MzListLayout], for single-column linear lists.
/// * [MzMasonryLayout], for variable-height multi-column layouts.
final class MzGridLayout extends MzSliverLayout {
  /// Creates an [MzGridLayout] delegating cell placement to [gridDelegate].
  ///
  /// When non-`null`, [estimatedItemExtent] and [estimatedHeaderExtent] must
  /// be finite and strictly positive and apply to full-width headers and
  /// footers before measurement.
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

  /// Creates an [MzGridLayout] with [crossAxisCount] cells per row via
  /// [SliverGridDelegateWithFixedCrossAxisCount], analogous to
  /// [GridView.count].
  ///
  /// Non-`const` for the same reason as [GridView.count]; [MzGridLayout.new]
  /// with a `const` [gridDelegate] supports compile-time constants.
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

  /// Creates an [MzGridLayout] with cells at most [maxCrossAxisExtent] wide
  /// via [SliverGridDelegateWithMaxCrossAxisExtent], analogous to
  /// [GridView.extent].
  ///
  /// Non-`const` like [GridView.extent]; [MzGridLayout.new] with a `const`
  /// [gridDelegate] supports compile-time constants.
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

  /// The Flutter [SliverGridDelegate] computing per-cell positions and sizes
  /// within each run of items.
  final SliverGridDelegate gridDelegate;

  @override
  final double? estimatedItemExtent;

  @override
  final double? estimatedHeaderExtent;

  @override
  bool get offsetsMonotonic =>
      gridDelegate.runtimeType == SliverGridDelegateWithFixedCrossAxisCount ||
      gridDelegate.runtimeType == SliverGridDelegateWithMaxCrossAxisExtent;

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

  /// Whether reorder previews lay out the reordered grid sequence.
  ///
  /// Sections restart grid runs, so a cell moved across a section header does
  /// not take its neighbor's cell directly.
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
    final breaksAt = (store.sectionEndsBefore == null ? laid : store)?.breaksAt;
    final spansAt = _spanTest(items, store);
    var from = start;
    while (from > 0 &&
        !spansAt(from - 1) &&
        !(laid!.breaksAt(from) && breaksAt!(from))) {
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
      sectionBreaksAt: breaksAt,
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

// Placeholder [SliverGridLayout] used when `crossAxisExtent <= padding.cross`
// so `MzItemPlaces` keeps `isList == false` without dividing by zero or
// collapsing grid cells into a 0-extent list.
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
