// ignore_for_file: cascade_invocations, one step per line

/// @docImport 'package:mz_slivers/src/layout/item_places.dart';
/// @docImport 'package:mz_slivers/src/widgets/mz_sliver_element.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
import 'package:mz_slivers/src/debug.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';
import 'package:mz_slivers/src/layout/mz_sliver_layout.dart';
import 'package:mz_slivers/src/render/layout_transition.dart';
import 'package:mz_slivers/src/render/pin_chains.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/render/scroll_anchoring.dart';
import 'package:mz_slivers/src/render/sliver_painter.dart';
import 'package:mz_slivers/src/render/sliver_reveal.dart';
import 'package:mz_slivers/src/render/tree_guides_painter.dart';
import 'package:mz_slivers/src/reorder/paint_state.dart';
import 'package:mz_slivers/src/widgets/extent_easing.dart';
import 'package:mz_slivers/src/widgets/mz_semantics.dart';
import 'package:mz_slivers/src/widgets/section_decoration.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';
import 'package:mz_slivers/src/widgets/sliver_semantics.dart';

/// The interface a [RenderMzSliver] uses to build and drop its item children,
/// like [RenderSliverBoxChildManager] for [RenderSliverMultiBoxAdaptor].
///
/// Implemented by [MzSliverElement].
@internal
abstract interface class MzSliverChildManager {
  void ensureBuilt(int index);
  void mountForFocus(int index);
  void batchUpdate({
    Iterable<int> builds = const <int>[],
    Iterable<int> drops = const <int>[],
    Iterable<int> promotions = const <int>[],
  });
  bool isBuilt(int index);
  Key? mountedKeyOf(int index);
  int? indexOfMountedKey(int index);
  bool keepsRowAt(int index);
  bool isStale(int index);
  bool isPlaceholder(int index);
  bool isOffscreenDeferred(int index);
  bool get pacesVisible;
  int? get staleRelayoutBudget;
  void layoutNextFrame();
  void didPaint();
  void beginLayout({
    required bool firstLayout,
    required bool jumping,
    required bool programmaticJump,
  });
  void endLayout();
  void refreshItemWiring();
}

// Relative change of the measured items' average that lays the list out
// again with it as the estimate of the items not measured yet.
const double _kEstimateDrift = 0.1;

// The estimate of the items not measured yet while every measured one has no
// extent and the layout gives no estimate.
const double _kZeroExtentFallback = 48;

/// The rect from [start] to [end] on the main axis and [crossStart] to
/// [crossEnd] on the cross axis, in paint coordinates of a sliver
/// [paintExtent] long that runs along [axis].
@internal
Rect paintRect(
  AxisDirection axis,
  double paintExtent,
  double start,
  double end,
  double crossStart,
  double crossEnd,
) => switch (axis) {
  .down => .fromLTRB(crossStart, start, crossEnd, end),
  .up => .fromLTRB(
    crossStart,
    paintExtent - end,
    crossEnd,
    paintExtent - start,
  ),
  .right => .fromLTRB(start, crossStart, end, crossEnd),
  .left => .fromLTRB(
    paintExtent - end,
    crossStart,
    paintExtent - start,
    crossEnd,
  ),
};

/// The paint origin of a box [extent] long at [main] on the main axis
/// and [cross] on the cross axis, in a sliver [paintExtent] long that runs
/// along [axis], from [base].
@internal
Offset paintOrigin(
  AxisDirection axis,
  double paintExtent,
  double main,
  double extent,
  double cross, [
  Offset base = .zero,
]) => switch (axis) {
  .down => Offset(base.dx + cross, base.dy + main),
  .right => Offset(base.dx + main, base.dy + cross),
  .up => Offset(base.dx + cross, base.dy + paintExtent - main - extent),
  .left => Offset(base.dx + paintExtent - main - extent, base.dy + cross),
};

/// A diagnostics flag named [name] that shows it while [value] is true.
@internal
FlagProperty debugFlag(String name, {required bool value}) =>
    FlagProperty(name, value: value, ifTrue: name);

/// A diagnostics property of an optional setting, shown only when given.
@internal
DiagnosticsProperty<T> debugSetting<T>(String name, T? value) =>
    DiagnosticsProperty<T>(name, value, defaultValue: null);

/// The state [RenderMzSliver] shares with the mixins it is made of
/// ([MzScrollAnchoring], [MzPinChains], [MzSliverReveal], [MzSliverPainting]).
///
/// Its only subclass is [RenderMzSliver], so its members stay monomorphic.
@internal
abstract class RenderMzSliverBase extends RenderSliver
    with RenderSliverHelpers, RenderSliverWithKeepAliveMixin {
  RenderMzSliverBase({
    required this.childManager,
    required this._vsync,
    required this._data,
    required this._layout,
    this._pinChainSlidesIntoSibling = false,
  });

  /// Builds and drops the item children; see [MzSliverChildManager].
  final MzSliverChildManager childManager;

  /// The [TickerProvider] of the layout transition: the list's [State],
  /// whose tickers follow the [TickerMode] at the list, as
  /// [RenderAnimatedSize.vsync].
  TickerProvider get vsync => _vsync;
  TickerProvider _vsync;

  /// Whether the list may animate: false while the platform or an enclosing
  /// [MediaQuery] asks for no animations ([MediaQueryData.disableAnimations]).
  ///
  /// Everything of the list that moves over time asks here: the glow of the
  /// tree guides, layout transitions, drags and reveals.
  bool get animates => _animates;
  bool _animates = true;

  // Optional FLIP layout-transition controller; allocated lazily only when
  // a transition duration is set.
  MzLayoutTransition? _transition;

  // Optional paint-only tree-guides controller; allocated lazily only when
  // [MzSliver.treeGuides] is non-null.
  MzSliverTreeGuidesController? _treeGuides;

  @internal
  MzSliverTreeGuidesController? get treeGuidesController => _treeGuides;

  /// Whether a layout transition is sliding items right now.
  bool get transitionActive => _transition?.active ?? false;

  /// The animation offset to add to [child]'s paint position.
  Offset transitionOffset(RenderBox child) =>
      _transition?.offsetOf(child) ?? Offset.zero;

  /// The direction the items' main axis runs on screen.
  AxisDirection get paintAxisDirection => applyGrowthDirectionToAxisDirection(
    constraints.axisDirection,
    constraints.growthDirection,
  );

  /// The viewport this sliver lays out in, when it is a [RenderViewportBase].
  RenderViewportBase<dynamic>? get enclosingViewport {
    final viewport = RenderAbstractViewport.maybeOf(this);
    return viewport is RenderViewportBase<dynamic> ? viewport : null;
  }

  /// The [ScrollPosition] of [enclosingViewport], if it has one.
  ScrollPosition? get scrollPosition {
    final offset = enclosingViewport?.offset;
    return offset is ScrollPosition ? offset : null;
  }

  /// The geometry of every item.
  final MzItemExtents items = MzItemExtents();

  // ---- Reorder ---------------------------------------------------------

  bool _reorderNeedsCompositing = false;

  @override
  bool get alwaysNeedsCompositing => _reorderNeedsCompositing;

  /// Recomputes whether [_reorderPaint] may push composited layers
  /// ([OffsetLayer] or [OpacityLayer]) and marks compositing bits dirty when
  /// that changes.
  @internal
  void syncReorderCompositing() {
    final next = _computeReorderNeedsCompositing();
    if (next == _reorderNeedsCompositing) return;
    _reorderNeedsCompositing = next;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  /// Syncs compositing bits for [_reorderPaint] and marks this sliver dirty
  /// for paint.
  @internal
  void markReorderPaintDirty() {
    syncReorderCompositing();
    markNeedsPaint();
  }

  /// Asserts that [caller] only pushes composited layers when
  /// [alwaysNeedsCompositing] is true.
  @internal
  bool debugAssertReorderCompositing(MzSliverReorderPaint caller) {
    assert(
      !identical(_reorderPaint, caller) || _reorderNeedsCompositing,
      'MzSliverReorderPaint pushed a composited layer without compositing.',
    );
    return true;
  }

  bool _computeReorderNeedsCompositing() {
    final r = _reorderPaint;
    if (r == null) return false;
    if (r.dragSourceItem >= 0 &&
        r.dragSourceMode == .ghost &&
        r.dragSourceOpacity > 0.0 &&
        r.dragSourceOpacity < 1.0) {
      return true;
    }
    if (r.companionOpacity > 0.0 &&
        r.companionOpacity < 1.0 &&
        (r.companionItems.length > 1 ||
            (r.companionItems.length == 1 &&
                r.companionItems.first != r.dragSourceItem))) {
      return true;
    }
    for (final child in mountedChildren) {
      final pd = pdOf(child);
      if (pd.displacementDx != 0.0 || pd.displacementDy != 0.0) return true;
    }
    return false;
  }

  /// What a reorder drag paints, while the list's reorder is on: made by the
  /// list's reorder engine (`MzReorderEngine.paintOf`), null for a list that
  /// does not reorder.
  ///
  /// Dropping it puts every item back where layout places it.
  MzSliverReorderPaint? get reorderPaint => _reorderPaint;
  MzSliverReorderPaint? _reorderPaint;
  set reorderPaint(MzSliverReorderPaint? value) {
    if (identical(_reorderPaint, value)) return;
    final old = _reorderPaint;
    _reorderPaint = value;
    old?.dispose();
    syncReorderCompositing();
    markNeedsPaint();
  }

  /// Item [index]'s laid-out box in this sliver's own coordinates (main
  /// axis from its natural offset, cross axis from the layout), unaffected
  /// by scrolling, pinning or drag displacement.
  ///
  /// Until the layout after a data change, an item past the previous items'
  /// geometry gets an empty box at the start.
  ({double main, double mainEnd, double cross, double crossEnd}) itemBox(
    int index,
  ) {
    if (index < 0 || index >= items.length) {
      return (main: 0, mainEnd: 0, cross: 0, crossEnd: 0);
    }
    final main = items.offsetAt(index);
    final cross = items.crossOffsetOf(index);
    return (
      main: main,
      mainEnd: main + items.extentAt(index),
      cross: cross,
      crossEnd: cross + items.crossExtentOf(index),
    );
  }

  /// How far [child] paints from where layout places it, in this sliver's
  /// paint coordinates: the reorder displacement (none for an item held at
  /// the viewport edge by its pin) plus the layout transition's slide.
  ///
  /// Paint, [applyPaintTransform] and hit testing all add it, so they
  /// agree, as the [RenderObject.applyPaintTransform] contract requires.
  Offset paintedDelta(RenderBox child, MzSliverParentData pd) {
    final transition = transitionOffset(child); // layout transition
    if (_reorderPaint == null) return transition;
    final dx = pd.paintedDisplacementDx;
    final dy = pd.paintedDisplacementDy;
    if (dx == 0.0 && dy == 0.0) return transition;
    return Offset(transition.dx + dx, transition.dy + dy);
  }

  /// [pd]'s painted reorder displacement along the main axis in scroll
  /// terms (positive towards the list's end).
  ///
  /// The displacement itself is a screen-space offset (it is pushed as an
  /// [OffsetLayer.offset]), so it is negated when the axis is reversed.
  double scrollMainDisplacement(MzSliverParentData pd) {
    if (_reorderPaint == null) return 0;
    final screen = constraints.axis == .vertical
        ? pd.paintedDisplacementDy
        : pd.paintedDisplacementDx;
    if (screen == 0.0) return 0;
    final reversed = axisDirectionIsReversed(paintAxisDirection);
    return reversed ? -screen : screen;
  }

  // ---- Pin-chain slide-into-sibling ------------------------------------
  bool _pinChainSlidesIntoSibling;

  /// See `MzSliver.pinning` (`MzPinRelease`).
  bool get pinChainSlidesIntoSibling => _pinChainSlidesIntoSibling;

  // ---- Rows clipped at pinned edges ------------------------------------
  bool _clipRowsAtPinnedEdges = true;

  /// See `MzSliver.pinning` (`MzSliverPinning.clipRows`).
  bool get clipRowsAtPinnedEdges => _clipRowsAtPinnedEdges;

  // ---- Data + Layout ---------------------------------------------------

  MzSliverChildDelegate _data;

  /// Delegate providing the items laid out by this sliver.
  ///
  /// Setting a new delegate re-indexes and marks the renderer for layout only
  /// when [MzSliverChildDelegate.structureChanged] returns `true` or a shown
  /// row declares a different extent.
  MzSliverChildDelegate get data => _data;

  /// See `MzSliver.sectionDecoration`.
  MzSectionDecoration? get sectionDecoration => _sectionDecoration;
  MzSectionDecoration? _sectionDecoration;

  /// See `MzSliver.sectionSpacing`.
  MzSectionSpacing? get sectionSpacing => _sectionSpacing;
  MzSectionSpacing? _sectionSpacing;

  /// The spacing resolved for each section start read so far (null for
  /// none), and the [sectionSpacing] that resolved it: a section is
  /// resolved as its start is read, and again as it lays out under another
  /// spacing.
  final Map<int, ({MzSectionSpacing by, MzSectionSpacing? spacing})>
  _spacingOf = {};

  // Space laid out before items by [sectionSpacing], one entry per item
  // with space; null when no section asks for any. Kept by [items], where
  // the layouts read it ([MzItemExtents.spaceForLayout]).
  MzSectionSpace? get _space => items.spaceForLayout;
  set _space(MzSectionSpace? value) => items.spaceForLayout = value;

  // The index [_space] was resolved against.
  MzSliverIndex? _spaceIndex;

  /// Space laid out before item [index] (0 when none).
  double spaceBefore(int index) => _space?[index] ?? 0;

  /// Returns whether item [index] lays out at a main extent known before layout
  /// (the layout's cells or item extent, or its declared extent).
  bool isItemRigid(int index) =>
      (_layout.itemsHaveRigidMainExtent &&
          !isSectionStart(index) &&
          !compiledIndex.isLooseFooter(index)) ||
      !compiledIndex.declaredAt(index).isNaN ||
      _layout.itemExtent != null;

  /// Resolves directional section decoration margins and decorations,
  /// skeleton padding and drop-section margins.
  TextDirection get textDirection => _textDirection;
  TextDirection _textDirection = .ltr;

  /// See `MzSliver.skeleton`.
  MzSliverSkeleton? get skeleton => _skeleton;
  MzSliverSkeleton? _skeleton;

  /// The state of `extentEasing`; null without it.
  MzExtentEasingState? extentEasingState;

  /// Returns whether item [item] is a non-pinning section start.
  ///
  /// Rigid layouts lay those across the cross axis at their own extent, not a
  /// cell's.
  bool isSectionStart(int item) => compiledIndex.isLooseHeader(item);

  /// The item the last reveal showed while the items around it wait for
  /// mount pacing, or -1: it mounts first, then the items nearest it, so
  /// the rows around a focus moved there (Home, End) fill in first.
  int fillAnchor = -1;

  MzSliverLayout _layout;
  MzSliverLayout get sliverLayout => _layout;

  int get itemCount => _data.childCount;

  bool layoutDirty = true;

  /// Whether any item is a header or a footer: lists without pay nothing
  /// for pinning.
  bool get hasPinnedItems =>
      compiledIndex.hasHeaders || compiledIndex.hasFooters;

  bool isPinnedItem(int index) {
    if (index < 0 || index >= compiledIndex.itemCount) return false;
    return compiledIndex.flagsAt(index) != 0;
  }

  // ---- Children --------------------------------------------------------

  /// Mounted children keyed by item index.
  ///
  /// HashMap = O(1) lookup; paint and hit-test walk `mountedChildren` instead
  /// for allocation-free iteration.
  final HashMap<int, RenderBox> itemChildren = HashMap<int, RenderBox>();

  /// Mounted children in item order (parallel to `itemChildren.values` but
  /// allocation-free to iterate), so they paint, hit-test and reach
  /// semantics in item order however scrolling mounted them: a row's
  /// shadow or focus ring stays under the next row.
  final List<RenderBox> mountedChildren = <RenderBox>[];

  /// The children kept alive outside the cache area, in item order: not
  /// laid out, painted, hit-tested or in semantics until it reaches them.
  List<RenderBox> get keptAliveChildren;

  // Lays out the item [child] at [constraints].
  void _layoutItem(RenderBox child, BoxConstraints constraints) {
    pdOf(child).layoutDeferred = false;
    child.layout(constraints, parentUsesSize: true);
  }

  /// Returns whether [child] is laid out for its item as the last layout placed
  /// it, so it may be painted, hit-tested and exposed to semantics: it has a
  /// size ([RenderBox.hasSize]) and was not deferred under mount pacing.
  bool isLaidOut(RenderBox child) =>
      child.hasSize && !pdOf(child).layoutDeferred;

  /// The index of the items: their kinds, pin parents and declared
  /// extents are read from it ([MzSliverIndex.flagsAt],
  /// [MzSliverIndex.pinParentAt], [MzSliverIndex.declaredAt]).
  late MzSliverIndex compiledIndex;

  // ---- Layout ----------------------------------------------------------

  double mainAxisExtentOf(RenderBox child) =>
      constraints.axis == .vertical ? child.size.height : child.size.width;

  /// Returns whether item [index] is mounted with real content and laid out, so
  /// its extent and offset come from a measurement rather than an estimate.
  bool itemMeasured(int index) {
    final child = itemChildren[index];
    return child != null &&
        child.hasSize &&
        isLaidOut(child) &&
        !childManager.isPlaceholder(index);
  }

  // The item each section ends at, by its place in
  // [MzSliverIndex.sectionIndices], cached per compiled index (0 until
  // found).
  Int32List _sectionEnds = Int32List(0);
  MzSliverIndex? _sectionEndsOf;

  /// One past the last item of the section started at [start]: at most its next
  /// boundary (the next section start at its depth or shallower, else the end
  /// of the list).
  ///
  /// Trailing items before the boundary that belong to an outer section (a
  /// parent that encloses [start]) or to none (top-level rows after a footer or
  /// an `itemAt(0)` row closed the group) are left out, so a section ends at
  /// its last item.
  int sectionEnd(MzSliverIndex index, int start) {
    if (!identical(_sectionEndsOf, index)) {
      _sectionEndsOf = index;
      _sectionEnds = Int32List(index.sectionIndices.length);
    }
    final place = index.sectionPlaceOf(start);
    if (place >= 0 && _sectionEnds[place] > 0) return _sectionEnds[place];
    final end = index.sectionEndOf(start);
    if (place >= 0) _sectionEnds[place] = end;
    return end;
  }

  /// Metadata for the section started at [header], for section-level
  /// callbacks ([MzSectionDecoration.builder], [MzSectionSpacing.builder],
  /// `MzReorderConfig.sectionDropIndicator`).
  MzSectionInfo sectionInfoOf(int header, {int? next}) {
    final index = compiledIndex;
    final end = next ?? sectionEnd(index, header);
    final place = index.sectionPlaceOf(header);
    final starts = index.sectionIndices;
    final isInnermost =
        place < 0 || place + 1 >= starts.length || starts[place + 1] >= end;
    return MzSectionInfo(
      headerIndex: header,
      depth: math.max(0, index.sectionDepthAt(header)),
      itemCount: math.max(0, end - header),
      isInnermost: isInnermost,
    );
  }

  /// Returns whether item [footer] is the footer, pinned or loose, of the
  /// section started at [header].
  bool isOwnFooter(int header, int footer) {
    final index = compiledIndex;
    return footer > header &&
        (index.isPinnedFooterAt(footer) || index.isLooseFooter(footer)) &&
        index.sectionParentAt(footer) == header;
  }

  /// Exclusive index at which pinned [header] stops pinning: its section end,
  /// skipping enclosing pinned footers (which pin at the trailing edge rather
  /// than pushing an inner header off before the next sibling header).
  int pinEndOf(int header) {
    var end = sectionEnd(compiledIndex, header);
    while (end < itemCount && compiledIndex.isPinnedFooterAt(end)) {
      end++;
    }
    return end;
  }

  // ---- The geometry of [items], read through the renderer ------------

  /// Smallest index whose item ends past [target] (an item ending exactly at it
  /// is left out, as in [SliverFixedExtentList]), or the last item when none
  /// does.
  ///
  /// A [target] at or before the start gives item 0. Binary search.
  int firstItemIntersecting(double target) => items.firstIntersecting(
    target,
    itemCount,
    monotonic: _layout.offsetsMonotonic,
  );

  /// Largest index whose item top is `< target`.
  int lastItemIntersecting(double target) =>
      items.lastIntersecting(target, itemCount);

  /// Where the items with something to show go on from item [i]: [i], or past
  /// the run of items the data or the layout gives no extent, which no pass
  /// builds or paints. An item measured to have none stays built, as its
  /// content may grow.
  int skipEmpty(int i) => items.extentAt(i) == 0 && isItemRigid(i)
      ? compiledIndex.stretchEndAfter(i)
      : i;

  /// First position in [sorted] (items in ascending bottom order) whose bottom
  /// (`offset + extent`) is past [line] (`>= line` when [strict], else
  /// `> line`).
  ///
  /// Allocation-free binary search.
  int firstBottomPast(List<int> sorted, double line, {bool strict = false}) {
    var lo = 0;
    var hi = sorted.length;
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      final i = sorted[mid];
      final b = items.offsetAt(i) + items.extentAt(i);
      (strict ? b < line : b <= line) ? lo = mid + 1 : hi = mid;
    }
    return lo;
  }
}

/// The render object of [MzSliver]: lays out, pins, paints and hit
/// tests the items its [childManager] builds.
///
/// Like [RenderSliverMultiBoxAdaptor], it keeps only the items in the cache
/// area (plus the active pinned headers and footers) mounted. Unlike it, the
/// geometry of every item (declared, measured or estimated) is held in typed
/// arrays computed by the [sliverLayout], so jumps and reveals land on exact
/// offsets.
///
/// Children paint where layout places them, shifted by a reorder drag's
/// displacement and a layout transition's slide. Hit testing,
/// [applyPaintTransform] and semantics use that painted position too.
@internal
class RenderMzSliver extends RenderMzSliverBase
    with
        MzScrollAnchoring,
        MzPinChains,
        MzSliverReveal,
        MzSliverPainting,
        MzLazySemanticsMixin
    implements MzItemExtentSource {
  /// Creates the render object of an [MzSliver].
  RenderMzSliver({
    required super.childManager,
    required super.vsync,
    required super.data,
    required super.layout,
    super.pinChainSlidesIntoSibling,
  }) {
    _adoptCompiledIndex(MzSliverIndex.of(_data), null);
  }

  /// Applies all configuration properties from [widget], [direction] and
  /// [animates] in one pass (replacing the 14-setter cascade in
  /// `RawMzSliver`).
  void updateFrom(
    RawMzSliver widget,
    TextDirection direction, {
    bool animates = true,
  }) {
    final list = widget.list;
    if (!identical(widget.vsync, _vsync)) {
      _vsync = widget.vsync;
      _transition?.resyncVsync();
      _treeGuides?.resyncVsync();
    }
    reorderPaint = widget.reorderEngine?.paintOf(this);
    final slide = list.pinning.release == MzPinRelease.slide;
    if (_pinChainSlidesIntoSibling != slide) {
      _pinChainSlidesIntoSibling = slide;
      markNeedsLayout();
    }
    if (_clipRowsAtPinnedEdges != list.pinning.clipRows) {
      _clipRowsAtPinnedEdges = list.pinning.clipRows;
      if (hasPinnedItems) markNeedsPaint();
    }
    if (list.scrollAnchoring != scrollAnchoring) {
      _anchor = list.scrollAnchoring ? MzScrollAnchor(this) : null;
    }
    if (list.extentEasing != _extentEasing) {
      _extentEasing = list.extentEasing;
      extentEasingState = _extentEasing == null ? null : MzExtentEasingState();
      markNeedsLayout();
    }
    if (animates != _animates) {
      _animates = animates;
      _treeGuides?.syncGlow();
      markNeedsPaint();
    }
    final transition = animates ? list.layoutTransition : null;
    if (transition != null || _transition != null) {
      (_transition ??= MzLayoutTransition(
        this,
      )).configure(transition?.duration, transition?.curve ?? Curves.easeInOut);
    }
    if (list.sectionDecoration != _sectionDecoration) {
      _sectionDecoration = list.sectionDecoration;
      if (_sectionDecoration == null) disposeSectionPainters();
      markNeedsPaint();
    }
    if (list.sectionSpacing != _sectionSpacing) {
      _sectionSpacing = list.sectionSpacing;
      if (_sectionSpacing != null &&
          isSectionSpacingBuilder(_sectionSpacing!) &&
          _spacingOf.isNotEmpty) {
        _spacingDirty = true;
        _staleSpacingCount = _spacingOf.length;
        markNeedsLayout();
      } else {
        _clearSpacing();
        _refreshSpace();
      }
    }
    final nextSkeleton = list.pacing?.placeholderBuilder == null
        ? (list.pacing?.skeleton ?? list.skeleton)
        : null;
    if (nextSkeleton != _skeleton) {
      _skeleton = nextSkeleton;
      markNeedsPaint();
    }
    if (direction != _textDirection) {
      _textDirection = direction;
      if (_layout.padding is! EdgeInsets) {
        layoutDirty = true;
        markNeedsLayout();
      }
      if (_semantics != null) markNeedsSemanticsUpdate();
      markNeedsPaint();
    }
    if (widget.semantics != _semantics || widget.semanticsId != _semanticsId) {
      _semantics = widget.semantics;
      _semanticsId = widget.semanticsId;
      if (_semantics == null || _semantics!.isDisabled) {
        stopWaitingForSemantics();
      }
      markNeedsSemanticsUpdate();
    }
    // Data before treeGuides and layout: treeGuides updates read itemCount and
    // treeInfoOf from the current delegate, and the layout setter no-ops when
    // the layout is unchanged.
    data = list.delegate;
    final nextGuides = list.treeGuides;
    if (nextGuides == null) {
      if (_treeGuides != null) {
        _treeGuides!
          ..detach()
          ..dispose();
        _treeGuides = null;
        markNeedsPaint();
      }
    } else if (_treeGuides case final ctrl?) {
      ctrl.update(nextGuides);
    } else {
      final ctrl = MzSliverTreeGuidesController(this, nextGuides);
      if (attached) ctrl.attach();
      _treeGuides = ctrl;
      markNeedsPaint();
    }
    _updateLayout(list.layout);
  }

  set data(MzSliverChildDelegate value) {
    if (identical(_data, value)) return;
    final old = _data;
    final index = compiledIndex;
    // A held version keeps the structure off screen; the rows on screen
    // are read again (kind and declared extent), as mz_table reads its
    // rows on every build: one call each, O(rows shown). Those that join them
    // later are asked as they do ([_checkDeclared]).
    final rows = MzRowReader(value);
    final oldRows = MzRowReader(old);
    bool kindChanged(int i) {
      final next = rows.kindOf(i);
      final prev = index.kindAt(i);
      if (next == prev) return false;
      // The index stores no level for plain items (itemAt(level)); compare
      // against the previous delegate when both sides are plain items.
      if (next.isItem && prev.isItem) return next != oldRows.kindOf(i);
      return true;
    }

    final restructured = value.structureChanged(old);
    final changed =
        restructured ||
        itemChildren.keys.any((i) => kindChanged(i) || _declaresAnew(rows, i));
    final next = changed
        ? MzSliverIndex.of(value)
        : index.measuring(value.measuredItems);
    // Read from the previous layout, so before the data swap.
    if (changed || !identical(next, index)) _anchor?.record();
    if (restructured) {
      _heldRow = null;
    } else if (changed && _anchor == null) {
      _holdRowAt(constraints.scrollOffset);
    }
    _data = value;
    // The index read the rows again if they changed, and told of its errors.
    if (!changed) rows.report();
    _newRows = !changed && value.itemRuns == null ? rows : null;
    _anyDeclaredAnew = false;
    _treeGuides?.onDataChanged(value.childCount);
    if (!changed && identical(next, index)) {
      if (_treeGuides != null && _treeInfoChanged(old, value)) {
        markNeedsPaint();
      }
      return;
    }
    _adoptCompiledIndex(next, index);
    if (changed) _clearSpacing();
    layoutDirty = true;
    markNeedsLayout();
  }

  // Whether item [i] of [rows] declares another extent than [compiledIndex]
  // holds.
  bool _declaresAnew(MzRowReader rows, int i) {
    final now = rows.extentOf(i);
    final held = compiledIndex.runExtentAt(i);
    return now != held && !(now.isNaN && held.isNaN);
  }

  // Set where [_data] took the place of data of its version, which
  // [compiledIndex] was read from: a row that joins the mounted ones is then
  // asked for its extent, and [_anyDeclaredAnew] tells whether one declared
  // another. The layout then reads all of them ([_readAgain]).
  MzRowReader? _newRows;
  bool _anyDeclaredAnew = false;

  void _checkDeclared(int index) {
    if (_newRows case final rows? when !_anyDeclaredAnew) {
      _anyDeclaredAnew = _declaresAnew(rows, index);
    }
  }

  // Reads every item again, holding the first row on screen with the view at
  // [line].
  void _readAgain(double line) {
    _newRows = null;
    _anyDeclaredAnew = false;
    _holdRowAt(line);
    final index = MzSliverIndex.of(_data);
    // A drag that follows its rows into the index may rebuild some.
    _inBuild(() => _adoptCompiledIndex(index, compiledIndex));
    _clearSpacing();
    layoutDirty = true;
  }

  // The first row that shows whole under the pinned ones as the items are read
  // again, where it was from the view's start, and the scroll offset then.
  ({int row, double top, double scrolled})? _heldRow;

  void _holdRowAt(double line) {
    if (layoutDirty || constraints.scrollOffset <= 0) return;
    final start = line + math.max(constraints.overlap, activeLeadingExtent);
    final last = lastItemIntersecting(line + constraints.remainingPaintExtent);
    final first = firstItemIntersecting(start);
    var row = first;
    while (row < last && items.offsetAt(row) < start - kEps) {
      row++;
    }
    if (items.offsetAt(row) < start - kEps) row = first;
    _heldRow = (
      row: row,
      top: items.offsetAt(row) - line,
      scrolled: constraints.scrollOffset,
    );
  }

  // How far reading the items again moved the [_heldRow], which the
  // measurements after it keep in place too ([anchorHeld]). A view that
  // scrolled since goes where it scrolled.
  double _heldRowMove() {
    final held = _heldRow;
    _heldRow = null;
    if (held == null || constraints.scrollOffset != held.scrolled) return 0;
    final top = items.offsetAt(held.row);
    anchorHeld = (held.row, top);
    return top - held.scrolled - held.top;
  }

  static bool _treeInfoChanged(
    MzSliverChildDelegate old,
    MzSliverChildDelegate next,
  ) {
    if (old.dataVersion != next.dataVersion) return true;
    if (old is MzSliverChildBuilderDelegate &&
        next is MzSliverChildBuilderDelegate) {
      return !identical(old.treeInfoBuilder, next.treeInfoBuilder);
    }
    return false;
  }

  // The spacing of section start [h] from [spacing], null for none.
  MzSectionSpacing? _resolveSpacing(
    MzSectionSpacing spacing,
    int h, {
    int? next,
  }) {
    final resolved = spacing.resolve(sectionInfoOf(h, next: next));
    return resolved == null || resolved.isEmpty ? null : resolved;
  }

  /// Cached [MzSectionSpacing] resolved for section start [headerIndex], or
  /// null when none applies.
  MzSectionSpacing? spacingForSection(int headerIndex) {
    final spacing = _sectionSpacing;
    if (spacing == null || spacing.isEmpty) return null;
    return (_spacingOf[headerIndex] ??= (
      by: spacing,
      spacing: _resolveSpacing(spacing, headerIndex),
    )).spacing;
  }

  // Whether a rebuilt `MzSectionSpacing.builder` may have stale entries in
  // `_spacingOf` awaiting lazy re-resolution on visible rows.
  bool _spacingDirty = false;
  int _staleSpacingCount = 0;

  // Resolves again the sections of the rows this pass lays out (and of
  // the row above them, which takes the space after the section above)
  // that another [sectionSpacing] resolved, as rows read again as they
  // show. When one of them changed, the spacing answers anew: every
  // section another spacing resolved is resolved again ([_refreshSpace]).
  // Returns whether the space changed.
  bool _respaceShown() {
    final spacing = _sectionSpacing;
    if (!_spacingDirty || spacing == null) return false;
    final index = compiledIndex;
    var changed = false;
    for (final row in itemChildren.keys) {
      for (var k = 0; k < 2; k++) {
        final i = row - 1 + k;
        if (i < 0 || i >= index.itemCount) continue;
        for (
          var h = index.sectionPlaceOf(i) >= 0 ? i : index.sectionParentAt(i);
          h >= 0;
          h = index.sectionParentAt(h)
        ) {
          final entry = _spacingOf[h];
          if (entry == null || identical(entry.by, spacing)) continue;
          final now = _resolveSpacing(spacing, h);
          _spacingOf[h] = (by: spacing, spacing: now);
          if (--_staleSpacingCount <= 0) _spacingDirty = false;
          if (now != entry.spacing) changed = true;
        }
      }
    }
    if (!changed) return false;
    _spacingOf.removeWhere((_, entry) => !identical(entry.by, spacing));
    _spacingDirty = false;
    _staleSpacingCount = 0;
    return _refreshSpace(inLayout: true);
  }

  // Makes [_space] from the spacing of every section start read,
  // resolving those not resolved yet; when it changed, the list lays out
  // again (asking for layout unless [inLayout]) and this returns true.
  // O(sections read).
  bool _refreshSpace({bool inLayout = false}) {
    final spacing = _sectionSpacing;
    final index = compiledIndex;
    _spaceIndex = index;
    MzSectionSpace? space;
    if (spacing != null && !spacing.isEmpty) {
      final gaps = <int, double>{};
      void add(int at, double gap) {
        if (gap != 0) gaps[at] = (gaps[at] ?? 0) + gap;
      }

      for (final h in index.sectionIndices) {
        final next = sectionEnd(index, h);
        final of = (_spacingOf[h] ??= (
          by: spacing,
          spacing: _resolveSpacing(spacing, h, next: next),
        )).spacing;
        if (of == null) continue;
        add(h, of.before);
        if (next > h + 1) add(h + 1, of.afterHeader);
        if (of.beforeFooter != 0 && isOwnFooter(h, next - 1)) {
          add(next - 1, of.beforeFooter);
        }
        add(next, of.after);
      }
      if (gaps.isNotEmpty) space = MzSectionSpace.fromGaps(gaps);
    }
    if (MzSectionSpace.same(space, _space)) return false;
    _space = space;
    layoutDirty = true;
    if (!inLayout) markNeedsLayout();
    return true;
  }

  /// See `MzSliver.scrollAnchoring`.
  ///
  /// Read when the next `data` arrives; changing it needs no layout.
  bool get scrollAnchoring => _anchor != null;
  MzScrollAnchor? _anchor;

  /// See `MzSliver.extentEasing`.
  MzExtentEasing? get extentEasing => _extentEasing;
  MzExtentEasing? _extentEasing;

  /// The state of [extentEasing], for tests.
  @visibleForTesting
  MzExtentEasingState? get debugExtentEasing => extentEasingState;

  // Offsets were recomputed by a pass that returned a scroll correction
  // before repositioning mounted children.
  bool _offsetsMovedPending = false;

  /// Whether the last layout was a jump the user made while scrolling (the
  /// scroll offset moved more than a viewport since the layout before it; see
  /// [userJumpPending]).
  ///
  /// Such a layout builds only the visible items, and the element holds back
  /// promoting deferred items until the scroll settles.
  bool get jumpedLastLayout => _jumpedLastLayout;
  bool _jumpedLastLayout = false;

  double _visibleStart = 0;
  double _visibleEnd = 0;

  /// Returns whether item [index] lays out at a known extent (declared, the
  /// layout's item extent, or rigid layout items) rather than a measured one.
  bool itemHasFixedExtent(int index) => compiledIndex.flagsAt(index) == 0
      ? isItemRigid(index)
      : !compiledIndex.declaredAt(index).isNaN;

  /// Returns whether item [index] shows its real content (it is built, and not
  /// a placeholder waiting for mount pacing).
  bool isItemMounted(int index) =>
      childManager.isBuilt(index) && !childManager.isPlaceholder(index);

  /// Has the next layout mount item [index] (an arrow key moves the focus
  /// to an item that is not built, or that waits for mount pacing) and
  /// then call [onMounted] with it, in a layout callback: [onMounted]
  /// focuses a node of the item and returns null, or returns the next
  /// item to mount and call it with (the item had no node to focus).
  ///
  /// Items build only in layout, as [RenderSliverMultiBoxAdaptor]'s
  /// children do ([RenderSliverMultiBoxAdaptor.childManager]): the key
  /// reveals the item first ([MzSliverReveal.revealItem]), so the layout
  /// that follows places it, mounts it whatever the mount pacing (it is
  /// the [fillAnchor], and the items around it fill in first) and lays it
  /// out in that pass. A newer request replaces this one.
  void focusItemInLayout(int index, int? Function(int index) onMounted) {
    if (index < 0 || index >= itemCount) return;
    fillAnchor = index;
    _pendingFocus = (item: index, onMounted: onMounted);
    markNeedsLayout();
  }

  /// The item a key asked the next layout to mount and focus
  /// ([focusItemInLayout]), or null.
  int? get pendingFocusItem => _pendingFocus?.item;

  /// Drops the request of [focusItemInLayout], if any: the focus moved to
  /// a mounted item first.
  void cancelFocusInLayout() => _pendingFocus = null;

  ({int item, int? Function(int index) onMounted})? _pendingFocus;

  // Mounts the item [focusItemInLayout] asked for, and the items its
  // callback asks for after it, in one layout callback, before the pass
  // lays its children out.
  void _mountPendingFocus() {
    final pending = _pendingFocus;
    if (pending == null) return;
    _pendingFocus = null;
    _inBuild(() {
      for (int? item = pending.item; item != null;) {
        if (item < 0 || item >= itemCount) return;
        fillAnchor = item;
        childManager.mountForFocus(item);
        item = pending.onMounted(item);
      }
    });
  }

  /// Lets item [index] mount at once when it is built in this frame, and
  /// the items around it fill in first (the focus goes there).
  void mountItemFirst(int index) {
    fillAnchor = index;
    markNeedsLayout();
  }

  /// The item of this layout's visible range nearest [index], or -1 when it
  /// shows none.
  ///
  /// Read between [MzSliverChildManager.beginLayout] and the builds: the layout
  /// then mounts it first, at once whatever the mount pacing, and the items
  /// around it fill in first (a focus that goes there lands in this frame).
  /// O(visible items).
  int fillFromVisibleItemNear(int index) {
    if (itemCount == 0) return -1;
    final first = firstItemIntersecting(_visibleStart);
    final last = lastItemIntersecting(_visibleEnd);
    if (last < first) return -1;
    final from = index.clamp(first, last);
    bool takes(int at) => kindOf(at).isItem && itemVisible(at);
    for (var d = 0; from - d >= first || from + d <= last; d++) {
      final after = from + d;
      if (after <= last && takes(after)) return fillAnchor = after;
      final before = from - d;
      if (d > 0 && before >= first && takes(before)) {
        return fillAnchor = before;
      }
    }
    return -1;
  }

  /// Returns whether item [index] lies in the cache area of this layout, where
  /// the layout keeps it mounted: the items that a layout builds for a key's
  /// focus ([focusItemInLayout]) outside it are left out by the next one.
  bool itemInCacheArea(int index) {
    if (index >= items.length) return false;
    final start = constraints.scrollOffset + constraints.cacheOrigin;
    final end = start + constraints.remainingCacheExtent;
    final top = items.offsetAt(index);
    return top < end && top + items.extentAt(index) > start;
  }

  /// Returns whether item [index] intersects the visible range of this layout.
  ///
  /// An item without geometry yet (the bootstrap measurement before the first
  /// layout) counts as visible.
  bool itemVisible(int index) {
    if (index >= items.length) return true;
    final top = items.offsetAt(index);
    return top < _visibleEnd && top + items.extentAt(index) > _visibleStart;
  }

  /// Returns whether header or footer [index] can mount on a later frame: it
  /// has a declared extent and scrolls like an item here.
  ///
  /// A header below the leading edge cannot be held there; a footer must also
  /// end before the trailing edge, where it pins. One without geometry yet
  /// always mounts at once.
  bool pinnedItemCanWait(int index) {
    if (index >= items.length || compiledIndex.declaredAt(index).isNaN) {
      return false;
    }
    final top = items.offsetAt(index);
    if (top <= _visibleStart) return false;
    return !compiledIndex.isPinnedFooterAt(index) ||
        top + items.extentAt(index) < _visibleEnd;
  }

  // Replaces the layout strategy.
  //
  // Named `sliverLayout` (not `layout`) because [RenderObject.layout] is
  // the framework's `layout(BoxConstraints)` method — defining a field
  // of the same name would collide.
  //
  // Marks the renderer for layout only when the new layout reports
  // [MzSliverLayout.shouldRelayout] against the old. Identical layout
  // instances cost nothing. Pure layout swaps **do not** re-index items
  // or rebuild item widgets — only positions / sizes recompute.
  void _updateLayout(MzSliverLayout value) {
    if (identical(_layout, value)) return;
    final old = _layout;
    if (value.runtimeType != old.runtimeType || value.shouldRelayout(old)) {
      _transition?.capture();
      if (value.estimatedItemExtent != old.estimatedItemExtent ||
          value.estimatedHeaderExtent != old.estimatedHeaderExtent) {
        _estimatesInUse = false;
      }
      _layout = value;
      layoutDirty = true;
      _notifyLayoutChanged = true;
      markNeedsLayout();
      return;
    }
    _layout = value;
    // Dividers and other paint-only properties.
    if (value.shouldRepaint(old)) markNeedsPaint();
  }

  // The extent of a header (else a footer) neither measured nor
  // declared: the average of the measured ones of its kind, else of the
  // other kind, else the layout's header estimate, else the average of
  // the measured items, else the layout's item extent or estimate, else 0. Rounded to 1/64 px, as
  // [_itemEstimateNow] is.
  double _pinnedEstimate({required bool header}) => _px64(
    (header
            ? items.averageMeasuredHeader ?? items.averageMeasuredFooter
            : items.averageMeasuredFooter ?? items.averageMeasuredHeader) ??
        _layout.estimatedHeaderExtent ??
        items.averageMeasuredItem ??
        _layout.itemExtent ??
        _layout.estimatedItemExtent ??
        0,
  );

  // [extent] rounded to 1/64 px, so that sums of estimates are exact.
  static double _px64(double extent) => (extent * 64).roundToDouble() / 64;

  double _lastLayoutCrossAxisExtent = double.nan;

  // The cross-axis and main-axis directions of the last layout: the layouts
  // place cross offsets for cross-axis direction and leading/trailing padding
  // for main-axis direction.
  AxisDirection? _lastLayoutCrossAxisDirection;
  AxisDirection? _lastLayoutAxisDirection;

  final Set<int> _previousPinned = <int>{};

  // Whether [mountedChildren] is in item order. A data update that moves
  // mounted children to other items clears it; the next layout sorts the
  // list again.
  bool _mountedSorted = true;

  static int _itemOf(RenderBox child) => pdOf(child).itemIndex;

  static int _compareItems(RenderBox a, RenderBox b) => _itemOf(a) - _itemOf(b);

  // The first place in [children], in item order, whose item is not
  // below [index].
  static int _lowerBoundByItem(List<RenderBox> children, int index) {
    var lo = 0;
    var hi = children.length;
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      _itemOf(children[mid]) < index ? lo = mid + 1 : hi = mid;
    }
    return lo;
  }

  // Adds [child], mounted at item [index], to [mountedChildren] in item
  // order: appended when it follows every mounted item (scrolling
  // forward), else inserted after a binary search over the few mounted
  // children.
  void _insertMounted(RenderBox child, int index) {
    final list = mountedChildren;
    if (!_mountedSorted || list.isEmpty || _itemOf(list.last) < index) {
      list.add(child);
      return;
    }
    list.insert(_lowerBoundByItem(list, index), child);
  }

  // Children parked at negative slots, awaiting a deferred unmount by the
  // element. They stay attached but are never laid out, painted, hit-tested
  // or exposed to semantics.
  final List<RenderBox> _parked = <RenderBox>[];

  // Children kept alive ([KeepAlive]) outside the cache area, in item
  // order: Flutter's keep-alive bucket. Like [_parked] they stay attached
  // and are never laid out, painted, hit-tested or exposed to semantics,
  // but they keep their item (and stay in [itemChildren]), and return to
  // [mountedChildren] when the cache area reaches them again
  // ([_restoreKeptAlive]). So a frame walks the cache area, not every row
  // a form ever kept alive.
  final List<RenderBox> _keptAlive = <RenderBox>[];

  // The children the last layout did not show in their places, and that new
  // data moved since: held by a pin, or kept alive ([_keepRows]).
  final Set<RenderBox> _shownElsewhere = <RenderBox>{};

  // Whether a child of [_keptAlive] may have let go of its keep-alive: the
  // list was marked for layout, as [KeepAlive] does when it does.
  bool _keptAliveReleased = false;

  @override
  void markNeedsLayout() {
    _keptAliveReleased = true;
    super.markNeedsLayout();
  }

  // Moves the children of [_keptAlive] whose item is in `[first, last]`
  // back to [mountedChildren], and, after a [_keptAliveReleased], those no
  // longer kept alive (the drops drop them). A binary search.
  //
  // The bucket holds plain items only: a new index, which can make one a
  // header, empties it first ([_adoptCompiledIndex]).
  void _restoreKeptAlive(int first, int last, [Set<int>? alive]) {
    final bucket = _keptAlive;
    if (_keptAliveReleased) {
      _keptAliveReleased = false;
      for (var k = bucket.length - 1; k >= 0; k--) {
        final pd = pdOf(bucket[k]);
        if (!pd.keepAlive) _unbucket(k);
      }
    }
    final lo = _lowerBoundByItem(bucket, first);
    while (lo < bucket.length && _itemOf(bucket[lo]) <= last) {
      _unbucket(lo);
    }
    if (alive != null && alive.isNotEmpty && bucket.isNotEmpty) {
      for (final i in alive) {
        if (i >= first && i <= last) continue;
        final k = _lowerBoundByItem(bucket, i);
        if (k < bucket.length && _itemOf(bucket[k]) == i) _unbucket(k);
      }
    }
  }

  // Moves `_keptAlive[k]` back to [mountedChildren], at its item's place.
  void _unbucket(int k) {
    final child = _keptAlive.removeAt(k);
    final pd = pdOf(child);
    final index = pd.itemIndex;
    pd.keptAlive = false;
    _insertMounted(child, index);
    _placeAt(pd, index);
    if (pd.displacementDx != 0.0 || pd.displacementDy != 0.0) {
      syncReorderCompositing();
    }
  }

  // Puts [pd]'s child at item [index]'s offsets, once the item has
  // geometry (an item a data change brings gets it in the next layout).
  void _placeAt(MzSliverParentData pd, int index) {
    if (index >= items.length ||
        (items.places == null && index >= items.offsetStore.length)) {
      return;
    }
    pd
      ..mainAxisOffset = items.offsetAt(index)
      ..crossAxisOffset = items.crossOffsetOf(index);
  }

  // Moves the mounted [child], kept alive outside the cache area, into
  // [_keptAlive] in item order, a parked child ([_detachParkedLayout]).
  void _bucket(RenderBox child) {
    final pd = pdOf(child);
    final index = pd.itemIndex;
    final wasDisplaced = pd.displacementDx != 0.0 || pd.displacementDy != 0.0;
    _removeMounted(child);
    pd
      ..keptAlive = true
      ..isPinned = false
      ..pinnedAwayFromNatural = false
      ..releaseDragLayers();
    _keptAlive.insert(_lowerBoundByItem(_keptAlive, index), child);
    _parkedSinceLayout.add(child);
    if (wasDisplaced) syncReorderCompositing();
  }

  // Takes [child] out of [_keptAlive] for a move or a drop, if there.
  void _leaveBucket(RenderBox child) {
    final pd = pdOf(child);
    if (!pd.keptAlive) return;
    final k = _keptAlive.indexOf(child);
    if (k >= 0) _unbucket(k);
  }

  // Children parked since the last layout, which that layout makes their
  // own relayout boundaries ([_detachParkedLayout]), as it does with the
  // children its own update parks.
  final List<RenderBox> _parkedSinceLayout = <RenderBox>[];

  // Makes each child parked since the last layout its own relayout
  // boundary: lays it out again, without using its size, with the
  // constraints it last had, which returns at once unless it needs layout.
  //
  // In the first layout of a new [sliverLayout], a row parked then was
  // rebuilt for the new item extent (fixed to measured, or a new fixed
  // extent), and laid out at the old one its content would overflow; it
  // gets the main axis the new layout gives its items instead
  // ([_parkedConstraints]). A parked child is not painted, so its size
  // does not matter.
  //
  // The list does not lay out parked children. One that sized itself to
  // its content (not a relayout boundary) and is then marked for layout
  // (an inherited text scale change below a pooled row) marks the list
  // too, and stays marked after the list's layout; the next mark inside
  // it failed Flutter's check that the marks reach a relayout boundary.
  // As a boundary, it is laid out on its own when marked, as a kept-alive
  // child of Flutter's lists is, and the list is not marked at all.
  // Costs a call per parked row, once.
  void _detachParkedLayout() {
    final newLayout = _passLaysOutNewLayout;
    for (final child in _parkedSinceLayout) {
      final pd = child.parentData;
      if (identical(child.parent, this) &&
          pd is MzSliverParentData &&
          (pd.itemIndex < 0 || pd.keptAlive) &&
          child.hasSize) {
        child.layout(
          newLayout ? _parkedConstraints(child.constraints) : child.constraints,
        );
      }
    }
    _parkedSinceLayout.clear();
  }

  // The [sliverLayout] and the index the last layout pass ran with: a
  // pass that runs with a layout that lays out differently, or with items
  // read again (their declared extents may be new), gives the rows it
  // parks its own main axis ([_passLaysOutNewLayout]).
  MzSliverLayout? _lastPassLayout;
  MzSliverIndex? _lastPassIndex;

  // Whether this layout pass is the first with a [sliverLayout] that lays
  // out differently from the last pass's ([MzSliverLayout.shouldRelayout])
  // or with another index; set as the pass begins.
  bool _passLaysOutNewLayout = false;

  // [last] (a parked row's constraints) with the main axis the current
  // layout and items give an item: bounded by the viewport for grid cells
  // and for rows that all declare their extents (sized for them, so they
  // may fill their extent), else free, as measured rows lay out.
  BoxConstraints _parkedConstraints(BoxConstraints last) {
    final vertical = constraints.axis == .vertical;
    final bounded =
        _layout.itemsHaveRigidMainExtent ||
        compiledIndex.firstUndeclaredUnpinned() < 0;
    final fixed = _layout.itemExtent;
    final min = fixed ?? 0.0;
    final max =
        fixed ??
        (bounded ? constraints.viewportMainAxisExtent : double.infinity);
    return vertical
        ? last.copyWith(minHeight: min, maxHeight: max)
        : last.copyWith(minWidth: min, maxWidth: max);
  }

  /// Returns whether [child] is kept alive ([KeepAlive]) outside the cache
  /// area, in the keep-alive bucket ([MzSliverParentData.keptAlive]): it is
  /// offstage.
  bool isKeptAliveOffstage(RenderBox child) => pdOf(child).keptAlive;

  /// Where item [index] is from the start of what this list paints. See
  /// [MzSliverState.itemSpan].
  ({double start, double end})? itemSpan(int index) {
    if (index < 0 || index >= itemCount || items.length < itemCount) {
      return null;
    }
    final pinned =
        pinnedHeaders.contains(index) || pinnedFooters.contains(index);
    // New data can have moved the pinned row away before the next layout.
    final child = pinned ? itemChildren[index] : null;
    final start =
        (child != null ? pdOf(child).mainAxisOffset : items.offsetAt(index)) -
        constraints.scrollOffset;
    return (start: start, end: start + items.extentAt(index));
  }

  /// The first and the last item that show between the pinned items, as last
  /// laid out (two binary searches); null before the first layout or with no
  /// items.
  ///
  /// With [whole], the first item is the first whose start shows (the items the
  /// leading edge cuts left out, while a later one shows; O(items cut)). With
  /// [underPinned], the first item is the one at the view's leading edge, under
  /// the pinned items there. See [MzSliverState.visibleRange].
  ({int first, int last})? visibleRange({
    bool whole = false,
    bool underPinned = false,
  }) {
    if (itemCount == 0 ||
        items.length < itemCount ||
        !(geometry?.visible ?? false)) {
      return null;
    }
    final start = _visibleStart + (underPinned ? 0 : activeLeadingExtent);
    final end = _visibleEnd - activeTrailingExtent;
    if (start >= end - kEps) return null;
    var first = firstItemIntersecting(start);
    final last = lastItemIntersecting(end);
    if (last < first ||
        items.offsetAt(first) >= end - kEps ||
        (last == first &&
            items.offsetAt(first) < start - kEps &&
            items.offsetAt(first) + items.extentAt(first) <= start + kEps)) {
      return null;
    }
    if (whole) {
      var at = first;
      while (at <= last && items.offsetAt(at) < start - kEps) {
        at++;
      }
      if (at <= last) first = at;
    }
    return (first: first, last: last);
  }

  // ---- Scratch buffers (reused across frames) --------------------------
  final List<int> _scratchBuilds = <int>[];
  final List<int> _scratchDrops = <int>[];
  final Map<int, double> _scratchPendingDeltas = <int, double>{};
  final List<int> _scratchMissingActive = <int>[];
  final List<int> _scratchPromotions = <int>[];
  final Set<int> _scratchAlive = <int>{};
  final List<int> _scratchAliveSorted = <int>[];
  final List<int> _scratchVisible = <int>[];
  final List<int> _scratchRest = <int>[];
  final List<RenderBox> _scratchKept = <RenderBox>[];

  // ---- Compiled index (a drag polls it to cancel on in-place mutation) --

  /// The compiled index of the current data, updated whenever the delegate
  /// or its items change.
  MzSliverIndex get index => compiledIndex;

  // ---- MzItemExtentSource ----------------------------------------------

  @override
  MzSliverItemKind kindOf(int index) => compiledIndex.kindAt(index);

  @override
  double extentOf(int index) {
    // The layout's item extent first, then the declared one, then the
    // measured one (MzSliverLayout.itemExtent states the precedence).
    if (_layout.itemExtent case final fixed?
        when compiledIndex.flagsAt(index) == 0) {
      return fixed;
    }
    final declared = compiledIndex.declaredAt(index);
    // A declared extent is the item's, pinned or not, as
    // SliverVariedExtentList lays every child out at its extent.
    if (!declared.isNaN) return declared;
    // Else measured, else estimated by kind ([MzItemExtents.estimates]).
    // The delegate's `itemExtent` is item-shaped and no header's.
    final measured = items.measuredAt(index);
    if (!measured.isNaN) return measured;
    return items.estimates[items.estimateKindAt(index)];
  }

  // The extent of an item not measured yet: the running average of the
  // measured items (when above 0), else the layout's
  // [MzSliverLayout.estimatedItemExtent], else the average of the measured
  // headers and footers, else [_kZeroExtentFallback].
  //
  // Rounded to 1/64 px, so measured rows correct the estimate by exact
  // amounts: once every row is measured, the scroll extent is exactly the
  // sum of their extents, without rounding noise.
  double get _itemEstimateNow {
    // Measured items with no extent (a row that builds nothing) are no
    // estimate for the rest: at 0 every item not measured would fit in the
    // view, and a layout would build them all.
    double? some(double? average) =>
        average != null && average > 0 ? average : null;
    return _px64(
      some(items.averageMeasuredItem) ??
          _layout.estimatedItemExtent ??
          some(items.averageMeasuredAnyPinned) ??
          _kZeroExtentFallback,
    );
  }

  // Whether rows were laid out by [MzItemExtents.estimates], which then stay
  // until a re-estimate corrects the scroll by what it moves ([_reestimate]).
  bool _estimatesInUse = false;

  // The estimates of the items, headers and footers neither measured nor
  // declared, from the rows measured ([MzItemExtents.estimates]).
  List<double> get _estimatesNow => [
    _itemEstimateNow,
    _pinnedEstimate(header: true),
    _pinnedEstimate(header: false),
    // A header that scrolls takes the app's header estimate, as one that
    // pins does, else an item's.
    _layout.estimatedHeaderExtent ?? _itemEstimateNow,
  ];

  // Takes [_estimatesNow], unless it is to [keep] those in use. The places
  // read them as they place ([MzItemPlaces]).
  void _setEstimates({bool keep = false}) {
    if (keep && _estimatesInUse) return;
    _estimatesInUse = itemCount > 0;
    items.estimates.setAll(0, _estimatesNow);
  }

  // Whether the averages of the measured rows moved more than
  // [_kEstimateDrift] away from the estimates, so the rows not measured
  // yet should be estimated again: the first sample (or the layout's
  // estimate) was no good guess for the rows.
  bool get _estimatesDrifted {
    final estimates = items.estimates;
    bool drifted(double? average, int kind, double now) =>
        average != null &&
        (now - estimates[kind]).abs() > _kEstimateDrift * estimates[kind];
    return drifted(items.averageMeasuredItem, 0, _itemEstimateNow) ||
        drifted(
          items.averageMeasuredHeader,
          1,
          _pinnedEstimate(header: true),
        ) ||
        drifted(items.averageMeasuredFooter, 2, _pinnedEstimate(header: false));
  }

  // Whether the rows not measured may take new estimates in this pass
  // ([again] if they did once).
  //
  // Those above [line] move the rows on screen, which only a scroll correction
  // makes up for. Under a parent that drops it, the rows on screen keep their
  // estimates. A pass that shows none of the rows on screen before has none to
  // hold: it takes the new ones, once, so that the rows the user scrolls to
  // from there lie at estimates of rows like them. But not ones that end the
  // list above the view.
  bool _mayReestimate(double line, {required bool again}) {
    if (acceptsScrollOffsetCorrection) return true;
    final first = line <= 0 ? 0 : firstItemIntersecting(line);
    var above = 0;
    while (above < first && !items.estimatedAt(above)) {
      above++;
    }
    return above == first ||
        !again &&
            items.keptRows.isEmpty &&
            items.totalExtent * _leastGrowth >
                line + constraints.remainingPaintExtent;
  }

  // The least that an estimate grows by as new ones are taken, 1 if none
  // shrinks: the list keeps at least this part of its extent.
  double get _leastGrowth {
    var least = 1.0;
    for (final (kind, now) in _estimatesNow.indexed) {
      final held = items.estimates[kind];
      if (now < held) least = math.min(least, now / held);
    }
    return least;
  }

  // Applies the measured [deltas] and returns how far they moved the row
  // the list holds in place: the first row the previous layout laid out
  // that this one keeps ([MzItemExtents.keptRows]), as [RenderSliverList]
  // keeps its first child and places new leading children above it, else
  // the row at [scrollOffset]. The viewport takes the move as a scroll
  // correction, so no row the user saw moves.
  double _applyHeightDeltas(Map<int, double> deltas, double scrollOffset) {
    if (maxHeaderExtentBound >= 0) {
      for (final MapEntry(key: i, value: extent) in deltas.entries) {
        if (compiledIndex.isPinnedHeaderAt(i) &&
            extent > maxHeaderExtentBound) {
          maxHeaderExtentBound = extent;
        }
      }
    }
    final minChanged = deltas.keys.reduce(math.min);
    return _anchorMove(scrollOffset, () {
      _layout.applyExtentChanges(
        extents: deltas,
        constraints: constraints,
        textDirection: _textDirection,
        itemCount: itemCount,
        items: this,
        sink: items,
      );
      items.invalidateRangeBounds(minChanged);
    });
  }

  // How far [place] moves the first row on screen that this layout keeps, up to
  // [_standing], else that one, else the row at [scrollOffset]. At the start of
  // the list nothing lies above it to correct into, and a negative move never
  // pulls [scrollOffset] below zero.
  double _anchorMove(double scrollOffset, void Function() place) {
    if (scrollOffset <= 0) {
      place();
      return 0;
    }
    final kept = items.keptRows;
    var anchor = -1;
    var visibleFallback = -1;
    for (final i in kept) {
      if (_standing >= 0 && i > _standing) break;
      if (items.offsetAt(i) + items.extentAt(i) <= scrollOffset) continue;
      if (visibleFallback < 0) visibleFallback = i;
      if (!childManager.isPlaceholder(i)) {
        anchor = i;
        break;
      }
    }
    if (anchor < 0) {
      anchor = visibleFallback >= 0
          ? visibleFallback
          : _standing >= 0
          ? _standing
          : firstItemIntersecting(scrollOffset);
    }
    final before = items.offsetAt(anchor);
    place();
    final delta = items.offsetAt(anchor) - before;
    return delta < -scrollOffset ? -scrollOffset : delta;
  }

  // Notes the mounted rows that the previous layout laid out and whose
  // places reach into `[start, end)`: the rows this layout keeps
  // ([MzItemExtents.keptRows]). Not those a pin held elsewhere or that were
  // kept alive out of the cache area: they were not on screen in their places.
  void _keepRows(double start, double end) {
    final kept = items.keptRows;
    var above = -1;
    for (final child in mountedChildren) {
      final i = _itemOf(child);
      if (!child.hasSize ||
          i >= items.length ||
          pdOf(child).isHeldByPin ||
          _shownElsewhere.contains(child)) {
        continue;
      }
      final top = items.offsetAt(i);
      if (top >= end || top + items.extentAt(i) <= start) continue;
      kept.add(i);
      if (_standing < 0 && above >= 0 && _anyEstimatedIn(above + 1, i)) {
        _standing = above;
      }
      above = i;
    }
    _shownElsewhere.clear();
  }

  // Whether an item of `[from, to)` is not measured. Items with nothing to
  // show, which no pass builds, take one step a run.
  bool _anyEstimatedIn(int from, int to) {
    for (var i = from; i < to; i = math.max(i + 1, skipEmpty(i))) {
      if (items.estimatedAt(i) && !itemHasFixedExtent(i)) return true;
    }
    return false;
  }

  // The last kept row before the first new one that is not measured, or -1. A
  // row after that is not held in place: it lies where an estimate put it, and
  // was never shown there. This layout measures all rows from this one on.
  int _standing = -1;

  // Before a full layout, builds and measures one item and one header or
  // footer without a declared extent, for each kind none of whose items
  // is measured yet, so [extentOf] estimates the items not laid out yet
  // from an item of their own kind: a short group header is no estimate
  // for its rows. A layout with an [MzSliverLayout.estimatedItemExtent]
  // (an [MzSliverLayout.estimatedHeaderExtent]) gives the items' (the
  // headers' and footers') estimate itself.
  //
  // Only the first layout does: a later sample far above the view would move
  // the rows on screen, and [_reestimate] corrects the scroll by what a new
  // average moves.
  void _inBuild(VoidCallback fn) =>
      invokeLayoutCallback<SliverConstraints>((_) => fn());

  void _bootstrapMeasure() {
    if (items.measuredItemCount == 0 && _layout.estimatedItemExtent == null) {
      var from = 0;
      for (var tries = 0; tries < 8; tries++) {
        final probe = _itemProbe(from);
        if (probe < 0) break;
        _measureSample(probe);
        if (childManager.isPlaceholder(probe)) break;
        if (items.averageMeasuredItem case final avg? when avg > 0) break;
        from = probe + 1;
      }
    }
    if (items.measuredHeaderCount == 0 &&
        items.measuredFooterCount == 0 &&
        _layout.estimatedHeaderExtent == null) {
      for (final i in compiledIndex.pinnedIndicesSorted) {
        if (compiledIndex.declaredAt(i).isNaN) {
          _measureSample(i);
          break;
        }
      }
    }
  }

  // Builds item [index] (none when negative), lays it out along an
  // unbounded main axis and records its extent.
  void _measureSample(int index) {
    if (index < 0) return;
    _inBuild(() => childManager.ensureBuilt(index));
    final child = itemChildren[index];
    if (child == null) return;
    final cross = constraints.crossAxisExtent;
    child.layout(
      constraints.axis == .vertical
          ? BoxConstraints.tightFor(width: cross)
          : BoxConstraints.tightFor(height: cross),
      parentUsesSize: true,
    );
    if (!childManager.isPlaceholder(index)) {
      _recordExtent(index, mainAxisExtentOf(child));
    }
  }

  // The first item without a declared extent that lays out at its
  // measured extent, or -1.
  //
  // Items of a fixed extent (declared, or the layout's) are
  // skipped: they lay out tight at that extent, and
  // measuring one here, along an unbounded main axis, would crash any row
  // that fills its extent (a `Column` with an `Expanded`). Rigid cells
  // leave only section starts to search.
  int _itemProbe([int from = 0]) {
    if (_layout.itemExtent != null) return -1;
    if (_layout.itemsHaveRigidMainExtent) {
      final index = compiledIndex;
      if (!index.hasLooseSections || _layout.estimatedHeaderExtent != null) {
        return -1;
      }
      for (final i in index.sectionIndices) {
        if (i >= from && index.flagsAt(i) == 0 && index.declaredAt(i).isNaN) {
          return i;
        }
      }
      for (var i = from; i < itemCount; i = index.segmentEndAfter(i)) {
        if (index.isLooseFooter(i) && index.declaredAt(i).isNaN) return i;
      }
      return -1;
    }
    return compiledIndex.firstUndeclaredUnpinned(from);
  }

  // Runs [MzSliverLayout.computeLayout] over every item, with the
  // estimates set first ([_setEstimates]).
  //
  // With [keepEstimate] (a new data, layout or cross extent), items not
  // measured yet keep the estimate they had: a new average moves the rows
  // the user sees with no scroll correction, so only [_reestimate], which
  // corrects the scroll, adopts one.
  //
  // With [keepPlaces] (only the constraints changed, over the items of the
  // last full layout), the estimates stay as they are, and places the
  // layout computes ([MzItemPlaces]) keep their pieces and take the new
  // cells: a resize costs the pieces, not the items, for a list and any
  // grid. Returns whether the layout laid every item (or piece) out, kept
  // pieces aside.
  bool _computeLayout({bool keepEstimate = false, bool keepPlaces = false}) {
    items.invalidateRangeBounds();
    if (!keepPlaces) _setEstimates(keep: keepEstimate);
    final layout = _layout;
    // Every offset is written anew: a pending move or placement is moot.
    final kept = keepPlaces ? items.places : null;
    if (items.deferred != null && items.keptRows.isNotEmpty) {
      items.placeThrough(items.keptRows.reduce(math.max));
    }
    items
      ..dropShift(keepPlaces: keepPlaces)
      ..totalExtent = layout.computeLayout(
        constraints: constraints,
        textDirection: _textDirection,
        itemCount: itemCount,
        items: this,
        sink: items,
      );
    // Computed places ([MzItemPlaces]) lay out their pieces, unless kept, and
    // a masonry the tiles after those it keeps.
    final laidOut = kept != null
        ? 0
        : items.places?.pieces ?? items.placedBefore - items.preserved;
    assert((debugItemsLaidOut += laidOut) >= 0, 'a debug count');
    items.collapseUniformCrossAxis(
      uniform: layout.itemsHaveUniformCrossAxis,
      count: itemCount,
    );
    return kept == null;
  }

  // Estimates the rows not measured yet again from the rows measured
  // ([_estimatesDrifted]), and returns how far that moved the row the list
  // holds in place ([_anchorMove]), for a scroll correction: the rows
  // above it take the new estimates off screen. Computed places
  // ([MzItemPlaces]) read the estimates as they place, so they lay
  // nothing out; a layout that stores its places lays out again, the rows
  // this layout keeps ([MzItemExtents.keptRows]) in hand.
  double _reestimate(double line) {
    maxHeaderExtentBound = -1;
    return _anchorMove(line, () {
      if (items.places != null) return _setEstimates();
      _computeLayout();
      assert(++debugFullLayouts > 0, 'a debug count');
    });
  }

  // ---- Item indexing ---------------------------------------------------

  // Adopts the tables of a compiled [MzSliverIndex], read-only.
  void _adoptCompiledIndex(MzSliverIndex pre, MzSliverIndex? old) {
    final n = pre.itemCount;
    assert(
      n == itemCount,
      'MzSliver: index item count does not match delegate.',
    );
    // Discard any pending deferred placement from the old index in O(1);
    // keep computed [_places] intact until the next layout pass replaces them.
    items.dropDeferred();
    // The layout puts them back if they stay outside the cache area.
    _shownElsewhere.addAll(_keptAlive);
    while (_keptAlive.isNotEmpty) {
      _unbucket(_keptAlive.length - 1);
    }
    _recordDeclared();
    _takeIndex(pre);

    _carryMeasurements();
    // Called as the delegate is replaced, before the element follows its
    // rows: the mounted rows are still at the old index's items.
    if (!identical(old, pre)) {
      onIndexReplaced?.call(old, childManager.mountedKeyOf);
    }
  }

  // Makes [index] the list's index, its pin chains as deep as its pins.
  void _takeIndex(MzSliverIndex index) {
    items.index = compiledIndex = index;
    final depths = index.maxPinDepth + 1;
    if (activeHeaderByDepth.length != depths) {
      activeHeaderByDepth = Int32List(depths)..fillRange(0, depths, -1);
      activeFooterByDepth = Int32List(depths)..fillRange(0, depths, -1);
    }
  }

  void _clearSpacing() {
    _spacingOf.clear();
    _spacingDirty = false;
    _staleSpacingCount = 0;
  }

  /// Hook the reorder controller sets for the drag in flight: called when a new
  /// index replaces the previous one, once the measurements moved to it, with
  /// the keys of the mounted rows by the previous indices
  /// ([MzSliverChildManager.mountedKeyOf]: the mounted rows have not followed
  /// the new index yet), so that the drag follows its rows into the new index
  /// before it lays out.
  ///
  /// The list keeps no key of a row that is not mounted.
  void Function(MzSliverIndex? previous, Key? Function(int) previousKeyAt)?
  onIndexReplaced;

  /// The key the mounted row at [index] built with: its identity, as a
  /// [SliverMultiBoxAdaptorElement] child's is its widget's key; null when
  /// no row is mounted there, or it built none
  /// ([MzSliverChildManager.mountedKeyOf]).
  @internal
  Key? mountedRowKeyAt(int index) => childManager.mountedKeyOf(index);

  /// Where the row at [index] of [previous] is in this list's index, by [key]
  /// through the delegate's key lookup.
  ///
  /// A mounted row the lookup does not place stays at its index while the data
  /// builds its key there ([MzSliverChildManager.keepsRowAt]), as the element
  /// keeps it. Null when the row is gone, or cannot be told apart from another
  /// (no key or no lookup).
  @internal
  int? indexOfRowFrom(MzSliverIndex? previous, int index, Key? key) {
    final now = compiledIndex;
    if (identical(previous, now)) return index;
    final lookup = _data.findChildIndexCallback;
    if (key == null || lookup == null) return null;
    if (lookup(key) case final j?) return j >= 0 && j < itemCount ? j : null;
    return childManager.mountedKeyOf(index) == key &&
            childManager.keepsRowAt(index)
        ? index
        : null;
  }

  // Records the extents the mounted rows that declared one were laid out at,
  // for the rows that declare none in the next index.
  void _recordDeclared() {
    for (final MapEntry(key: i, value: child) in itemChildren.entries) {
      if (child.hasSize && !compiledIndex.declaredAt(i).isNaN) {
        _recordExtent(i, mainAxisExtentOf(child));
      }
    }
  }

  // Moves the measured extents to the rows' items in [compiledIndex]: a
  // keyed row's where the data's key lookup finds it, on screen or not
  // ([MzSliverChildDelegate.findChildIndexCallback]), and the others' at
  // their index. A mounted row goes where its element goes
  // ([MzSliverChildManager.indexOfMountedKey],
  // [MzSliverChildManager.keepsRowAt]); its element has not moved yet.
  void _carryMeasurements() {
    final lookup = _data.findChildIndexCallback;
    items.carry(compiledIndex.itemCount, (i, key) {
      if (key == null || lookup == null) return i;
      if (!itemChildren.containsKey(i)) return lookup(key);
      return childManager.indexOfMountedKey(i) ??
          (childManager.keepsRowAt(i) ? i : null);
    });
  }

  // ---- Child attach / detach ------------------------------------------

  @override
  void setupParentData(covariant RenderObject child) {
    if (child.parentData is! MzSliverParentData) {
      child.parentData = MzSliverParentData();
    }
    super.setupParentData(child);
  }

  /// Returns whether [start] is in an item of a list that parked it, or in a
  /// list in such an item: as if unmounted (see [MzSliver.pacing]), and under a
  /// disabled [TickerMode].
  static bool inParkedItem(RenderObject start) {
    RenderObject? walker = start;
    while (walker != null) {
      final pd = walker.parentData;
      if (pd is MzSliverParentData &&
          pd.itemIndex < 0 &&
          walker.parent is RenderMzSliver) {
        return true;
      }
      walker = walker.parent;
    }
    return false;
  }

  /// Walks up from [start] to find the enclosing item's [MzSliverParentData]
  /// and the owning sliver.
  ///
  /// Shared by focus traversal and reveal.
  static ({int itemIndex, RenderMzSliver sliver, RenderBox child})?
  itemAncestor(RenderObject start) {
    RenderObject? walker = start;
    while (walker != null) {
      final pd = walker.parentData;
      if (pd is MzSliverParentData) {
        final parent = walker.parent;
        // Parked children sit at negative slots and are not part of the list.
        if (parent is RenderMzSliver && pd.itemIndex >= 0) {
          return (
            itemIndex: pd.itemIndex,
            sliver: parent,
            child: walker as RenderBox,
          );
        }
        return null;
      }
      walker = walker.parent;
    }
    return null;
  }

  // Takes parked [child] out of semantics. The list no longer visits it,
  // yet Flutter rebuilds a semantics boundary inside it when something
  // marks it (until the list's own update, which leaves it out), and
  // such a row describes data it no longer shows. Clearing its semantics
  // makes Flutter skip it until the list visits it again. Free while no
  // semantics owner listens.
  void _leaveSemantics(RenderBox child) {
    if (owner?.semanticsOwner == null) return;
    child.clearSemantics();
    markNeedsSemanticsUpdate();
  }

  void adoptItemChild(int index, RenderBox child) {
    if (index < 0) {
      _parked.add(child);
      adoptChild(child);
      pdOf(child).itemIndex = index;
      return;
    }
    itemChildren[index] = child;
    _insertMounted(child, index);
    adoptChild(child);
    final pd = pdOf(child);
    pd
      ..itemIndex = index
      ..isPinned = false
      ..pinnedAwayFromNatural = false;
    _placeAt(pd, index);
    if (_reorderPaint != null) {
      final wasDisplaced = pd.displacementDx != 0.0 || pd.displacementDy != 0.0;
      pd.resetDrag();
      if (wasDisplaced) syncReorderCompositing();
    }
    _checkDeclared(index);
  }

  void _releaseItemChild(int index, RenderBox child) {
    if (identical(itemChildren[index], child)) itemChildren.remove(index);
  }

  void moveItemChild(int oldIndex, int newIndex, RenderBox child) {
    final pd = pdOf(child);
    _leaveBucket(child);
    if (newIndex < 0) {
      if (oldIndex >= 0) {
        _releaseItemChild(oldIndex, child);
        _removeMounted(child);
        if (_reorderPaint != null) {
          final wasDisplaced =
              pd.displacementDx != 0.0 || pd.displacementDy != 0.0;
          pd.resetDrag();
          if (wasDisplaced) syncReorderCompositing();
        }
        _parked.add(child);
        _parkedSinceLayout.add(child);
        _leaveSemantics(child);
        markNeedsLayout();
      }
      pd.itemIndex = newIndex;
      return;
    }
    if (oldIndex < 0) {
      _parked.remove(child);
      _insertMounted(child, newIndex);
      markNeedsSemanticsUpdate();
      _checkDeclared(newIndex);
    } else {
      _releaseItemChild(oldIndex, child);
      if (oldIndex != newIndex) _mountedSorted = false;
    }
    itemChildren[newIndex] = child;
    if (pd.isHeldByPin) _shownElsewhere.add(child);
    pd
      ..itemIndex = newIndex
      ..isPinned = false
      ..pinnedAwayFromNatural = false;
    _placeAt(pd, newIndex);
    markNeedsLayout();
  }

  void dropItemChild(int index, {RenderBox? expectedChild}) {
    final child = expectedChild ?? itemChildren[index];
    if (child == null) return;
    var wasDisplaced = false;
    if (child.parentData case final MzSliverParentData pd) {
      wasDisplaced = pd.displacementDx != 0.0 || pd.displacementDy != 0.0;
      pd.resetDrag();
    }
    if (index < 0) {
      _parked.remove(child);
    } else {
      if (identical(itemChildren[index], child)) itemChildren.remove(index);
      _leaveBucket(child);
      _removeMounted(child);
    }
    dropChild(child);
    if (wasDisplaced) syncReorderCompositing();
  }

  @override
  List<RenderBox> get keptAliveChildren => _keptAlive;

  // Removes [child] from the mounted list, keeping the others in order: a
  // linear scan and shift over typically ≤ 40 entries.
  void _removeMounted(RenderBox child) {
    final pos = mountedChildren.indexOf(child);
    if (pos >= 0) mountedChildren.removeAt(pos);
  }

  // Offstage zero-size [OverlayPortal] anchor adopted while reorder is
  // configured so the floating drag proxy inherits this sliver's ancestor
  // scope (e.g. `Scaffold`/`Material`, `Theme`, `Directionality`) even if
  // all item rows scroll out of view.
  RenderBox? _proxyPortal;

  void adoptProxyPortal(RenderBox child) {
    _proxyPortal = child;
    adoptChild(child);
    markNeedsLayout();
  }

  void dropProxyPortal(RenderBox child) {
    if (identical(_proxyPortal, child)) _proxyPortal = null;
    dropChild(child);
  }

  // ---- Framework traversal --------------------------------------------

  // Visits every child in order: mounted, parked, kept-alive, and offstage
  // drag-proxy portal, with zero intermediate iterables or list allocations.
  void _forEachChild(void Function(RenderBox child) visit) {
    for (var i = 0; i < mountedChildren.length; i++) {
      visit(mountedChildren[i]);
    }
    for (var i = 0; i < _parked.length; i++) {
      visit(_parked[i]);
    }
    for (var i = 0; i < _keptAlive.length; i++) {
      visit(_keptAlive[i]);
    }
    if (_proxyPortal case final portal?) visit(portal);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _treeGuides?.attach();
    for (var i = 0; i < mountedChildren.length; i++) {
      mountedChildren[i].attach(owner);
    }
    for (var i = 0; i < _parked.length; i++) {
      _parked[i].attach(owner);
    }
    for (var i = 0; i < _keptAlive.length; i++) {
      _keptAlive[i].attach(owner);
    }
    _proxyPortal?.attach(owner);
    if (owner.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  void _resetTransient() {
    cancelReveal();
    stopScrollEndWait();
    _anchor?.clear();
    _heldRow = null;
    anchorHeld = null;
    _pendingFocus = null;
  }

  @override
  void detach() {
    _resetTransient();
    _transition?.detach();
    _treeGuides?.detach();
    disposePaintLayers();
    // Clear cached semantics links so reparenting this sliver into a new
    // viewport (e.g. via GlobalKey) does not leave stale parent pointers.
    if (owner?.semanticsOwner != null) clearSemantics();
    super.detach();
    for (var i = 0; i < mountedChildren.length; i++) {
      mountedChildren[i].detach();
    }
    for (var i = 0; i < _parked.length; i++) {
      _parked[i].detach();
    }
    for (var i = 0; i < _keptAlive.length; i++) {
      _keptAlive[i].detach();
    }
    _proxyPortal?.detach();
    // A drag bound to this renderer ends with it.
    onRendererDetached?.call();
  }

  /// Hook called by the reorder controller during drag pickup to subscribe to
  /// detach notifications.
  ///
  /// Cleared on cleanup.
  void Function()? onRendererDetached;

  /// Hook called after [performLayout] finishes following a [sliverLayout]
  /// change so an active drag can resync its axis and displacements.
  void Function()? onLayoutChanged;

  /// Requests [onLayoutChanged] after the next [performLayout] pass completes.
  @internal
  void requestLayoutSync() => _notifyLayoutChanged = true;
  bool _notifyLayoutChanged = false;

  // Whether the next layout refreshes the items' reorder wrappers; see
  // [refreshItemWiringInLayout].
  bool _itemWiringStale = false;

  /// Has the next layout ask the mounted items' reorder wrappers to check what
  /// they build, and rebuild the ones that changed, inside that layout.
  ///
  /// For a change found while the tree builds (semantics turned on by a widget
  /// as it mounts), when the items may not be marked to rebuild but this
  /// frame's layout still runs.
  void refreshItemWiringInLayout() {
    _itemWiringStale = true;
    markNeedsLayout();
  }

  @override
  void dispose() {
    _resetTransient();
    _transition?.dispose();
    _treeGuides?.dispose();
    final reorderPaint = _reorderPaint;
    _transition = null;
    _treeGuides = null;
    _reorderPaint = null;
    _reorderNeedsCompositing = false;
    reorderPaint?.dispose();
    _anchor = null;
    _clearSpacing();
    _space = null;
    _spaceIndex = _sectionEndsOf = _lastPassIndex = null;
    _sectionEnds = Int32List(0);
    _lastPassLayout = null;
    onIndexReplaced = null;
    onRendererDetached = onLayoutChanged = null;
    _parkedSinceLayout.clear();
    items.clear();
    _forEachChild(dropChild);
    mountedChildren.clear();
    _parked.clear();
    _keptAlive.clear();
    _shownElsewhere.clear();
    itemChildren.clear();
    _proxyPortal = null;
    disposeSectionPainters();
    disposePaintLayers();
    super.dispose();
  }

  @override
  void redepthChildren() {
    for (var i = 0; i < mountedChildren.length; i++) {
      redepthChild(mountedChildren[i]);
    }
    for (var i = 0; i < _parked.length; i++) {
      redepthChild(_parked[i]);
    }
    for (var i = 0; i < _keptAlive.length; i++) {
      redepthChild(_keptAlive[i]);
    }
    if (_proxyPortal case final portal?) redepthChild(portal);
  }

  @override
  void visitChildren(RenderObjectVisitor visitor) => _forEachChild(visitor);

  // Stable partition of [builds]: items intersecting the visible range
  // first, then the rest of the cache zone, each in original order.
  //
  // With an [anchor] item (>= 0), the visible ones nearest it come first.
  // Returns how many of [builds] are visible.
  int _sortVisibleFirst(
    List<int> builds,
    double visibleStart,
    double visibleEnd, [
    int anchor = -1,
  ]) {
    final visible = _scratchVisible..clear();
    final rest = _scratchRest..clear();
    for (final i in builds) {
      final top = items.offsetAt(i);
      final inView = top + items.extentAt(i) > visibleStart && top < visibleEnd;
      (inView ? visible : rest).add(i);
    }
    if (anchor >= 0 && visible.length > 1) {
      visible.sort((a, b) {
        final byDistance = (a - anchor).abs().compareTo((b - anchor).abs());
        return byDistance != 0 ? byDistance : a.compareTo(b);
      });
    }
    builds
      ..clear()
      ..addAll(visible)
      ..addAll(rest);
    return visible.length;
  }

  // Single-entry constraint cache for [_measureConstraints]: reused across
  // frames like [_cachedTightConstraints].
  double _cachedMeasureCross = double.nan;
  bool _cachedMeasureVertical = true;
  BoxConstraints? _cachedMeasureConstraints;

  // Constraints that measure item [index]: its cross extent, any main
  // extent.
  BoxConstraints _measureConstraints(int index, bool isVertical) {
    final cross = items.crossExtentOf(index);
    final cached = _cachedMeasureConstraints;
    if (cached != null &&
        cross == _cachedMeasureCross &&
        isVertical == _cachedMeasureVertical) {
      return cached;
    }
    _cachedMeasureCross = cross;
    _cachedMeasureVertical = isVertical;
    return _cachedMeasureConstraints = isVertical
        ? .tightFor(width: cross)
        : .tightFor(height: cross);
  }

  // Constraints for item [index]: tight when [isItemRigid], else
  // measuring.
  BoxConstraints _itemConstraints(int index, bool isVertical) {
    if (!isItemRigid(index)) return _measureConstraints(index, isVertical);
    final crossExt = items.crossExtentOf(index);
    final mainExt = items.extentAt(index);
    // Rows of one size share their constraints, across frames too: every
    // mounted row lays out each frame.
    final cached = _cachedTightConstraints;
    if (cached != null &&
        crossExt == _cachedTightCross &&
        mainExt == _cachedTightMain &&
        isVertical == _cachedTightVertical) {
      return cached;
    }
    assert(++debugItemConstraintsBuilt > 0, 'a debug count');
    _cachedTightCross = crossExt;
    _cachedTightMain = mainExt;
    _cachedTightVertical = isVertical;
    return _cachedTightConstraints = isVertical
        ? BoxConstraints.tightFor(width: crossExt, height: mainExt)
        : BoxConstraints.tightFor(height: crossExt, width: mainExt);
  }

  // The last tight item constraints [_itemConstraints] built, and what
  // for.
  BoxConstraints? _cachedTightConstraints;
  double _cachedTightCross = double.nan;
  double _cachedTightMain = double.nan;
  bool _cachedTightVertical = true;

  // Records the measured extent of item [index], laid out as
  // [child], and queues the change in [_scratchPendingDeltas].
  void _measureItem(int index, RenderBox child) {
    // A placeholder's size is not the item's size; keep the estimate until
    // the real content is promoted and measured.
    if (isItemRigid(index) || childManager.isPlaceholder(index)) return;
    _recordMeasured(index, child);
  }

  void _recordExtent(int index, double extent) => items.record(
    index,
    extent,
    key: _data.findChildIndexCallback == null
        ? null
        : childManager.mountedKeyOf(index),
  );

  // Records [child]'s extent as item [index]'s measurement, including one
  // that matches the estimate (the running average counts every measured
  // item), and queues a changed extent in [_scratchPendingDeltas].
  void _recordMeasured(int index, RenderBox child) {
    final measured = mainAxisExtentOf(child);
    final was = items.measuredAt(index);
    if (was != measured) _recordExtent(index, measured);
    // A row measured for the first time no longer takes the estimate.
    if (was.isNaN || items.extentAt(index) != measured) {
      _scratchPendingDeltas[index] = measured;
    }
  }

  // Lays out the header or footer [index], built as [child], tight at
  // its declared extent, else at its measuring constraints, queueing a
  // changed extent in [_scratchPendingDeltas].
  void _layoutPinned(int index, RenderBox child, bool isVertical) {
    if (!compiledIndex.declaredAt(index).isNaN) {
      return _layoutItem(child, _itemConstraints(index, isVertical));
    }
    _layoutItem(child, _measureConstraints(index, isVertical));
    _recordMeasured(index, child);
  }

  // Builds [builds] in one build scope and lays out [builds] and the already
  // built [restored] from the keep-alive bucket. Returns how far the
  // measurements moved the row held at [line], or null for no change.
  double? _buildAndMeasure(
    List<int> builds,
    List<int> restored, {
    required double line,
  }) {
    if (builds.isNotEmpty) {
      _inBuild(() => childManager.batchUpdate(builds: builds));
    }
    _scratchPendingDeltas.clear();
    final isVertical = constraints.axis == .vertical;
    for (final index in builds.followedBy(restored)) {
      final child = itemChildren[index];
      if (child == null) continue;
      if (compiledIndex.flagsAt(index) != 0) {
        _layoutPinned(index, child, isVertical);
      } else {
        _layoutItem(child, _itemConstraints(index, isVertical));
        _measureItem(index, child);
      }
    }
    return _scratchPendingDeltas.isEmpty
        ? null
        : _applyHeightDeltas(_scratchPendingDeltas, line);
  }

  // Moves every mounted child to its item's offsets and clears its
  // pinning mark.
  void _placeMounted() {
    for (final child in mountedChildren) {
      final pd = pdOf(child);
      final index = pd.itemIndex;
      pd
        ..mainAxisOffset = items.offsetAt(index)
        ..crossAxisOffset = items.crossOffsetOf(index)
        ..isPinned = false
        ..pinnedAwayFromNatural = false;
    }
  }

  /// Requests a next-frame relayout to drop keep-alive items released during
  /// active layout or build.
  @internal
  void requestKeepAliveCleanup() => childManager.layoutNextFrame();

  @override
  void performLayout() {
    if (mzSliverCounters case final counters?) counters.layouts++;
    _layOut();
    _newRows?.report();
    _proxyPortal?.layout(const BoxConstraints.tightFor(width: 0, height: 0));
    if (_notifyLayoutChanged) {
      _notifyLayoutChanged = false;
      onLayoutChanged?.call();
    }
    assert(_debugCheckChildLists(), 'checks the child lists after layout');
  }

  bool _debugCheckChildLists() {
    bool sorted(List<RenderBox> list) {
      for (var k = 1; k < list.length; k++) {
        if (_itemOf(list[k - 1]) >= _itemOf(list[k])) return false;
      }
      return true;
    }

    var allMine = true;
    _forEachChild((c) {
      if (!identical(c.parent, this)) allMine = false;
    });
    final listed = mountedChildren.followedBy(_keptAlive);
    return itemChildren.length == mountedChildren.length + _keptAlive.length &&
        allMine &&
        !listed.any(
          (c) => _itemOf(c) < 0 || !identical(itemChildren[_itemOf(c)], c),
        ) &&
        !_keptAlive.any((c) => !pdOf(c).keptAlive) &&
        !_parked.any((c) => _itemOf(c) >= 0 || mountedChildren.contains(c)) &&
        (!_mountedSorted || sorted(mountedChildren)) &&
        sorted(_keptAlive);
  }

  // One layout pass, in phases. It reports its geometry, or asks the
  // viewport for a scroll correction.
  //
  // A correction is decided in one place per phase, the first source that
  // applies winning, and asked once: the viewport then lays the list out
  // again at the corrected offset, as [RenderSliverList] asks when a
  // child before the viewport measures differently.
  //
  // Where a correction comes from, by phase (first that applies wins):
  //
  //  * before building ([_correctionBeforeBuild]): the anchor a data
  //    change recorded, or the row held as its items were read again; a
  //    reveal's first move; extent easing's far jump;
  //  * after measuring ([_measureAndPlace]): the anchor held across a
  //    data change; with extent easing the list's end, for a pass laid out
  //    from it; else every move the rows measured in this pass made (above
  //    the view, filled in, re-estimated, pinned rows recovered);
  //  * before reporting: a reveal's last move.
  //
  // Each stops at the end of the scroll range ([correctionWithinRange]).
  void _layOut() {
    final scrollOffset = constraints.scrollOffset;

    // Phase 0: the geometry follows the data, layout and cross extent.
    _beginPass();
    final offsetsRecomputed = _resolveFreshness();
    extentToldTo = items.totalExtent;
    // A reveal asked for an item past the items, with the data this pass
    // lays out.
    adoptRevealItem();

    // Phase 1: a correction before any row builds at the old offset.
    final easing = extentEasingState;
    final (:correction, :pinEnd) = _correctionBeforeBuild(easing);
    if (_correct(correction)) {
      // The corrected pass must still move mounted children to the
      // offsets this pass recomputed.
      _offsetsMovedPending |= offsetsRecomputed;
      return;
    }

    // Phases 2 to 4: build, measure and place the rows and the pins.
    final (:pending, :revealing) = _measureAndPlace(
      scrollOffset,
      pinEnd: pinEnd,
      easing: easing,
      offsetsRecomputed: offsetsRecomputed,
    );
    if (_anyDeclaredAnew) {
      _readAgain(scrollOffset + pending);
      return _layOut();
    }
    if (!revealing) {
      final correction = _correctionFor(pending);
      if (_correct(correction)) {
        easing?.corrected(correction);
        return;
      }
    }

    // Phase 5: the pinned rows' places.
    final paintExtent = calculatePaintOffset(
      constraints,
      from: 0,
      to: items.totalExtent,
    );
    placePins(scrollOffset: scrollOffset, paintExtent: paintExtent);
    // Snapshot the active pin set for next frame's targeted un-pin.
    _previousPinned
      ..clear()
      ..addAll(pinnedHeaders)
      ..addAll(pinnedFooters);

    // Phase 6: the reveal's correction, else the geometry.
    if (revealing) {
      final last = revealCorrection();
      if (_correct(last != 0 ? last : _correctionFor(0))) return;
    }
    _reportGeometry(paintExtent);
  }

  // Phase 1: the correction a pass asks for before any row builds at the
  // old offset, and whether it lays the list out from its end (`pinEnd`).
  //
  // The first that applies wins: the anchor a data change recorded; the
  // first move of a reveal asked while this
  // layout was pending (new data, the list's first layout), so the item
  // shows in this frame; extent easing's far jump. Rounding noise is no
  // correction: the viewport would apply it and lay out again, and near
  // the end the scroll range it re-clamps can keep that going past its
  // layout cycle limit.
  //
  // With extent easing, a pass whose viewport ends at the list's end lays
  // the list out from its end: rows measured there move the scroll
  // offset, not the end ([MzExtentEasing]). So does a pass that starts
  // past the end of the range this layout's extent gives (fewer rows
  // while scrolled to the end): it lands at the new end once the rows
  // there are measured. Both land there by a correction, so neither does
  // under a parent that takes none.
  ({double correction, bool pinEnd}) _correctionBeforeBuild(
    MzExtentEasingState? easing,
  ) {
    // An anchor held across a data change counts the shift in.
    var correction = (_anchor?.resolve() ?? 0) + _heldRowMove();
    if (anchorHeld == null) correction += _remeasureShift;
    _remeasureShift = 0;
    // A position past the end goes there once the rows there are measured
    // (`pinEnd`).
    if (correction != 0) correction = correctionWithinRange(correction);
    if (correction.abs() <= kEps) {
      correction = revealFirstMove();
    }
    final pos = scrollPosition;
    final overscrolled =
        pos != null &&
        pos.hasPixels &&
        pos.hasContentDimensions &&
        pos.pixels > pos.maxScrollExtent + kEps;
    final pinEnd =
        correction == 0 &&
        (easing != null
            ? easing.beginPass(
                scrollOffset: constraints.scrollOffset,
                remaining: constraints.remainingPaintExtent,
                total: items.totalExtent,
                hasTrailing: _hasTrailingSliver(),
                overscrolled: overscrolled,
              )
            : pastRangeEnd()) &&
        !revealPending &&
        anchorHeld == null &&
        acceptsScrollOffsetCorrection;
    if (correction == 0 && !pinEnd && !revealPending && anchorHeld == null) {
      correction =
          easing?.jumpCorrection(
            scrollOffset: constraints.scrollOffset,
            lastOffset: lastLayoutScrollOffset,
            viewportExtent: constraints.viewportMainAxisExtent,
            remaining: constraints.remainingPaintExtent,
            total: items.totalExtent,
          ) ??
          0;
    }
    return (correction: correction, pinEnd: pinEnd);
  }

  // Phases 2 to 4: builds and drops the rows of the cache area, measures
  // and places them and the active pinned rows. Returns the correction
  // their measurements ask for (0 for none), and whether a pending reveal
  // is placing its item, which the corrections that keep the rows on
  // screen in place give way to (see [revealCorrection]).
  //
  // The first that applies wins: the anchor held across a data change
  // (every row measured before it moves it, not only the rows wholly
  // above the scroll offset); with extent easing, for a pass laid out from
  // the end ([pinEnd]), the correction that keeps the list's end at the
  // viewport's end; else the sum of the moves of the rows measured above
  // the view, the rows filled in, a re-estimate and the pinned rows
  // recovered.
  ({double pending, bool revealing}) _measureAndPlace(
    double scrollOffset, {
    required bool pinEnd,
    required MzExtentEasingState? easing,
    required bool offsetsRecomputed,
  }) {
    final endCorrection = !pinEnd || easing == null
        ? null
        : () => easing.endCorrection(
            scrollOffset: constraints.scrollOffset,
            remaining: constraints.remainingPaintExtent,
            total: items.totalExtent,
          );
    bool asksForEnd() =>
        items.totalExtent != extentToldTo ||
        (easing?.pinnedToReported ?? false);
    final viewportExtent = constraints.viewportMainAxisExtent;
    final visibleOnly = _beginWindow(
      scrollOffset,
      viewportExtent,
      pinEnd: pinEnd,
    );
    final cacheStart = visibleOnly
        ? scrollOffset
        : scrollOffset + constraints.cacheOrigin;
    final cacheEnd = visibleOnly
        ? scrollOffset + constraints.remainingPaintExtent
        : cacheStart + constraints.remainingCacheExtent;
    _keepRows(cacheStart, cacheEnd);
    _buildAndDrop(cacheStart, cacheEnd, scrollOffset, viewportExtent);
    _mountPendingFocus();
    final measuredItems = items.measuredCount;
    _layoutChildren(scrollOffset);
    final revealing = revealPending && revealLive();

    var pending = 0.0;
    final respaced = _respaceShown();
    if (respaced) {
      pending = _anchorMove(scrollOffset, () {
        final savedKept = items.keptRows.toList(growable: false);
        items.keptRows.clear();
        try {
          _computeLayout(keepEstimate: true);
        } finally {
          items.keptRows.addAll(savedKept);
        }
        layoutDirty = false;
      });
    }
    final moved = respaced || _scratchPendingDeltas.isNotEmpty;
    if (moved || pinEnd) {
      if (_scratchPendingDeltas.isNotEmpty) {
        pending += _applyHeightDeltas(_scratchPendingDeltas, scrollOffset);
      }
      pending = _settleRange(
        heldCorrection(anchorHeld) ?? pending,
        cacheStart,
        cacheEnd,
        measuredBefore: measuredItems,
        revealing: revealing,
        endShift: endCorrection == null
            ? null
            : () => asksForEnd() ? endCorrection() : 0,
      );
    }
    anchorHeld = null;
    if (endCorrection != null && asksForEnd()) pending = endCorrection();
    childManager.endLayout();
    _placeChildren(moved: moved || pinEnd || offsetsRecomputed);
    return (pending: pending, revealing: revealing);
  }

  bool _hasTrailingSliver() {
    final forward = constraints.growthDirection == .forward;
    for (RenderObject node = this; ; node = node.parent!) {
      final RenderSliver? Function(RenderSliver) next;
      switch (node.parent) {
        case final RenderViewportBase<dynamic> viewport:
          next = forward ? viewport.childAfter : viewport.childBefore;
        case final RenderSliverMainAxisGroup group:
          next = forward ? group.childAfter : group.childBefore;
        case RenderSliver():
          continue;
        default:
          return false;
      }
      for (var s = next(node as RenderSliver); s != null; s = next(s)) {
        if (s.geometry == null || s.geometry!.scrollExtent > 0) return true;
      }
    }
  }

  // Scroll corrections asked for since the last pass that reported its
  // geometry, in debug builds.
  int _debugCorrections = 0;

  // The scroll correction a pass that moved the row it holds by [moved] asks
  // for, to the end of the scroll range at most ([correctionWithinRange]); 0
  // when the row stays where that put it: under a parent that takes no
  // correction, or for rounding noise.
  double _correctionFor(double moved) {
    final bounded = correctionWithinRange(moved);
    return bounded.abs() > kEps && acceptsScrollOffsetCorrection ? bounded : 0;
  }

  // Asks the viewport to apply [correction] and lay out again, unless it
  // is zero, as every sliver returns a
  // [SliverGeometry.scrollOffsetCorrection]: the viewport bounds the
  // layout cycles ([RenderViewportBase]). Each
  // correction comes from rows measured in the pass, so the chain ends once
  // the rows in range are measured. Returns whether it asked.
  bool _correct(double correction) {
    if (correction == 0 || !acceptsScrollOffsetCorrection) return false;
    assert(() {
      if (++_debugCorrections > debugMostCorrections) {
        debugMostCorrections = _debugCorrections;
      }
      return true;
    }(), 'tracks correction chains in debug builds');
    geometry = SliverGeometry(scrollOffsetCorrection: correction);
    return true;
  }

  /// The longest run of scroll corrections between two reported
  /// geometries so far, in debug builds.
  @visibleForTesting
  int debugMostCorrections = 0;

  // Resets the per-pass state before [performLayout] builds anything.
  void _beginPass() {
    if (!_mountedSorted) {
      mountedChildren.sort(_compareItems);
      _mountedSorted = true;
    }
    final last = _lastPassLayout;
    _passLaysOutNewLayout =
        last != null &&
        ((!identical(last, _layout) &&
                (last.runtimeType != _layout.runtimeType ||
                    _layout.shouldRelayout(last))) ||
            !identical(_lastPassIndex, compiledIndex));
    _lastPassLayout = _layout;
    _lastPassIndex = compiledIndex;
    if (_parkedSinceLayout.isNotEmpty) _detachParkedLayout();
    if (_itemWiringStale) {
      _itemWiringStale = false;
      _inBuild(childManager.refreshItemWiring);
    }
    _scratchBuilds.clear();
    _scratchDrops.clear();
    _scratchPendingDeltas.clear();
    items.keptRows.clear();
    _standing = -1;
    pinnedHeaders.clear();
    pinnedFooters.clear();
  }

  // Phase 0: brings the item geometry up to date with the data, layout and
  // cross extent: a full layout, or a cross-axis move only. Returns
  // whether the offsets the mounted children sit at moved.
  bool _resolveFreshness() {
    if (!identical(_spaceIndex, compiledIndex) &&
        (_sectionSpacing != null || _space != null)) {
      _refreshSpace(inLayout: true);
    }
    final axisChanged = paintAxisDirection != _lastLayoutAxisDirection;
    final crossChanged =
        constraints.crossAxisExtent != _lastLayoutCrossAxisExtent ||
        constraints.crossAxisDirection != _lastLayoutCrossAxisDirection;
    var recomputed = layoutDirty || axisChanged || crossChanged;
    var crossMoved = false;
    if (recomputed) {
      if (itemCount > 0 && !_estimatesInUse) _bootstrapMeasure();
      final keepPlaces =
          !layoutDirty && !axisChanged && items.length == itemCount;
      if (!_computeLayout(keepEstimate: true, keepPlaces: keepPlaces)) {
        recomputed = false;
        crossMoved = true;
      } else {
        layoutDirty = false;
        maxHeaderExtentBound = -1;
        assert(++debugFullLayouts > 0, 'a debug count');
      }
      _lastLayoutCrossAxisExtent = constraints.crossAxisExtent;
      _lastLayoutCrossAxisDirection = constraints.crossAxisDirection;
      _lastLayoutAxisDirection = paintAxisDirection;
      if (onLayoutChanged != null) _notifyLayoutChanged = true;
      if (_dropStaleMeasurements()) recomputed = true;
    }
    return recomputed || crossMoved;
  }

  // The cross extent the items measured at, and how far dropping the
  // measurements of another moved the rows at the scroll offset.
  double _measuredAcross = double.nan;
  double _remeasureShift = 0;

  // Drops the measurements of the items not mounted once the items have
  // another cross extent, where their content may take another main extent:
  // the mounted ones measure again in this pass. Returns whether it did.
  bool _dropStaleMeasurements() {
    var plain = 0;
    while (plain < itemCount && compiledIndex.flagsAt(plain) != 0) {
      plain = compiledIndex.segmentEndAfter(plain);
    }
    if (plain >= itemCount) return false;
    final across = items.crossExtentOf(plain);
    final stale = !_measuredAcross.isNaN && across != _measuredAcross;
    _measuredAcross = across;
    if (!stale) return false;
    final dropped = <int>[];
    items.carry(itemCount, (i, _) {
      if (itemChildren.containsKey(i)) return i;
      if (compiledIndex.flagsAt(i) != 0 || !isItemRigid(i)) dropped.add(i);
      return null;
    });
    if (dropped.isEmpty) return false;
    _remeasureShift = _anchorMove(constraints.scrollOffset, () {
      if (items.places case final places?) {
        places.applyChanges({for (final i in dropped) i: double.nan});
        items.invalidateRangeBounds();
      } else {
        _computeLayout(keepEstimate: true);
      }
    });
    return true;
  }

  // Tells the child manager how this pass builds, and returns whether it
  // is a jump the user makes while scrolling.
  //
  // Such a jump (a scrollbar thumb drag, a fast fling) replaces the whole
  // window every frame: only the visible items build, as placeholders,
  // and the cache area fills in the next frame, once scrolling settles.
  // A jump to the end with [pinEnd] mounts its rows at once, as a
  // programmatic jump does: the end is placed from their measurements.
  bool _beginWindow(
    double scrollOffset,
    double viewportExtent, {
    required bool pinEnd,
  }) {
    final firstLayout = lastLayoutScrollOffset == null;
    var (user: jumping, programmatic: programmaticJump) = scrollJump(
      scrollOffset,
      viewportExtent,
    );
    if (pinEnd && jumping) {
      jumping = false;
      programmaticJump = true;
    }
    _jumpedLastLayout = jumping;
    // Lays out again in the next frame, so a list that stops on this
    // frame fills its cache area and promotes its placeholders.
    if (jumping) childManager.layoutNextFrame();
    _visibleStart = scrollOffset;
    _visibleEnd = scrollOffset + constraints.remainingPaintExtent;
    childManager.beginLayout(
      firstLayout: firstLayout,
      jumping: jumping,
      programmaticJump: programmaticJump,
    );
    return jumping;
  }

  // Phase 1: builds the items of the cache area `[cacheStart, cacheEnd)`
  // and the active pinned items, drops the rest, and mounts the real
  // content of placeholders that should show it now, in one build scope.
  void _buildAndDrop(
    double cacheStart,
    double cacheEnd,
    double scrollOffset,
    double viewportExtent,
  ) {
    final firstCacheIdx = firstItemIntersecting(cacheStart);
    final lastCacheIdx = lastItemIntersecting(cacheEnd);
    final index = compiledIndex;
    final anyPins = index.hasHeaders || index.hasFooters;
    final alive = _scratchAlive..clear();
    final aliveSorted = _scratchAliveSorted..clear();
    if (anyPins) {
      computeActiveChains(scrollOffset);
      visitChains(alive.add);
      final pinned = index.pinnedIndicesSorted;
      for (
        var k = firstBottomPast(pinned, cacheStart);
        k < pinned.length && items.offsetAt(pinned[k]) < cacheEnd;
        k++
      ) {
        alive.add(pinned[k]);
      }
    }

    if (_keptAlive.isNotEmpty) {
      _restoreKeptAlive(firstCacheIdx, lastCacheIdx, anyPins ? alive : null);
    }

    final cm = childManager;
    final promotions = _scratchPromotions..clear();
    final revealItem = pendingRevealItem ?? fillAnchor;
    if (anyPins) {
      aliveSorted
        ..addAll(alive)
        ..sort();
      for (final i in aliveSorted) {
        if (!cm.isBuilt(i) || cm.isStale(i)) {
          _scratchBuilds.add(i);
        } else if (cm.isPlaceholder(i)) {
          promotions.add(i);
        }
      }
    }
    for (var i = firstCacheIdx; i <= lastCacheIdx; i++) {
      if (anyPins && index.flagsAt(i) != 0) continue;
      if (skipEmpty(i) case final next when next > i) {
        i = next - 1;
        continue;
      }
      if (!cm.isBuilt(i) || cm.isStale(i)) {
        _scratchBuilds.add(i);
      } else if (i == revealItem
          ? cm.isPlaceholder(i)
          : !cm.pacesVisible && itemVisible(i) && cm.isOffscreenDeferred(i)) {
        promotions.add(i);
      }
    }
    for (final child in mountedChildren) {
      final pd = pdOf(child);
      final i = pd.itemIndex;
      final drop = anyPins && index.flagsAt(i) != 0
          ? !alive.contains(i)
          : (i < firstCacheIdx || i > lastCacheIdx || skipEmpty(i) > i) &&
                !(_transition?.holds(child) ?? false);
      if (drop) pd.keepAlive ? _scratchKept.add(child) : _scratchDrops.add(i);
    }
    if (_scratchKept.isNotEmpty) {
      _scratchKept.forEach(_bucket);
      _scratchKept.clear();
    }
    for (final child in _keptAlive) {
      final i = _itemOf(child);
      if (cm.isStale(i)) _scratchBuilds.add(i);
    }

    // Visible items claim real content (and the frame's mount budget)
    // first; cache zone items fall back to placeholders sooner. Without
    // this, cache rows above the viewport would mount first after a jump
    // and spend the budget the visible rows need. After a reveal, the
    // visible items nearest the revealed one go first.
    if (_scratchBuilds.length > 1 || fillAnchor >= 0) {
      final visibleBuilds = _sortVisibleFirst(
        _scratchBuilds,
        scrollOffset,
        scrollOffset + viewportExtent,
        fillAnchor,
      );
      // Every visible item is built: the reveal's rows have filled in.
      if (visibleBuilds == 0) fillAnchor = -1;
    }
    if (_scratchBuilds.isNotEmpty ||
        _scratchDrops.isNotEmpty ||
        promotions.isNotEmpty) {
      _inBuild(
        () => childManager.batchUpdate(
          builds: _scratchBuilds,
          drops: _scratchDrops,
          promotions: promotions,
        ),
      );
    }
    // After the builds: a row of the data before reads another row's values.
    if (_parkedSinceLayout.isNotEmpty) _detachParkedLayout();
  }

  // Whether [a] and [b] bound an item's main axis alike.
  static bool _sameMainExtent(
    BoxConstraints a,
    BoxConstraints b,
    bool isVertical,
  ) => isVertical
      ? a.minHeight == b.minHeight && a.maxHeight == b.maxHeight
      : a.minWidth == b.minWidth && a.maxWidth == b.maxWidth;

  // Phases 2 and 3: lays out the active pinned items and the mounted
  // items, queueing their measured extents in [_scratchPendingDeltas].
  //
  // Fixed-extent items outside the painted range whose cross-axis
  // constraints changed (a cross-axis resize, new padding or columns) lay
  // out a few per frame: their extent cannot change, so the offsets stay
  // right, and until laid out they are neither painted, hit-tested nor in
  // semantics. An item whose main extent changed lays out at it in this
  // frame, as [_detachParkedLayout] lays out the rows a new item extent
  // parks: its content is built for its extent (a density, the text
  // scale), and the rows rebuilt for the new one would lay out at the old
  // one first, under their own relayout boundaries, and overflow it.
  void _layoutChildren(double scrollOffset) {
    final isVertical = constraints.axis == .vertical;
    final anyPins = hasPinnedItems;
    for (final index in _scratchAliveSorted) {
      if (itemChildren[index] case final child?) {
        _layoutPinned(index, child, isVertical);
      }
    }
    var staleRelayouts = childManager.staleRelayoutBudget ?? -1;
    final paintEnd = scrollOffset + constraints.remainingPaintExtent;
    for (final child in mountedChildren) {
      final index = pdOf(child).itemIndex;
      if (anyPins && compiledIndex.flagsAt(index) != 0) continue;
      final c = _itemConstraints(index, isVertical);
      if (isItemRigid(index) &&
          child.hasSize &&
          child.constraints != c &&
          _sameMainExtent(child.constraints, c, isVertical)) {
        final top = items.offsetAt(index);
        if ((top + items.extentAt(index) <= scrollOffset || top >= paintEnd) &&
            !(_transition?.holds(child) ?? false)) {
          if (staleRelayouts == 0) {
            // Spread over frames on purpose; one that reaches the painted
            // range is laid out in that frame.
            pdOf(child).layoutDeferred = true;
            childManager.layoutNextFrame();
            continue;
          }
          if (staleRelayouts > 0) staleRelayouts--;
        }
      }
      _layoutItem(child, c);
      _measureItem(index, child);
    }
  }

  // Phase 3b: the rows of the cache range `[cacheStart, cacheEnd)` were chosen
  // from estimates, and measuring them moved the items. Makes the other moves
  // that follow from it (the headers and footers that pin now, a new estimate)
  // and builds the rows each move brings into the range, until none is left
  // out, as [RenderSliverList] adds children until its range is covered. A
  // layout with columns needs this after every move: the row held in place
  // tells nothing about the other columns.
  //
  // Returns how far the row held moved, [pending] included. The range moves by
  // the correction this pass will ask for (to the end by [endShift], to the
  // item while [revealing]), so the corrected pass finds its rows measured,
  // however far the estimates were off: the viewport allows few passes.
  double _settleRange(
    double pending,
    double cacheStart,
    double cacheEnd, {
    required int measuredBefore,
    required bool revealing,
    required double Function()? endShift,
  }) {
    final scrollOffset = constraints.scrollOffset;
    final held = anchorHeld;
    var correction = pending;
    var estimatedFrom = measuredBefore;
    // The items known to be built, `[builtFrom, builtTo)`.
    var builtFrom = 0;
    var builtTo = 0;

    double? fill(double shift) {
      _scratchBuilds.clear();
      _scratchRest.clear();
      final first = firstItemIntersecting(cacheStart + shift);
      final last = lastItemIntersecting(cacheEnd + shift);
      for (var i = first; i <= last; i++) {
        if (i >= builtFrom && i < builtTo) {
          i = builtTo - 1;
          continue;
        }
        if (skipEmpty(i) case final next when next > i) {
          i = next - 1;
          continue;
        }
        if (!childManager.isBuilt(i) || childManager.isStale(i)) {
          _scratchBuilds.add(i);
        } else if (itemChildren[i] case final c? when pdOf(c).keptAlive) {
          _leaveBucket(c);
          _scratchRest.add(i);
        }
      }
      final joined = first <= builtTo && last + 1 >= builtFrom;
      builtFrom = joined ? math.min(first, builtFrom) : first;
      builtTo = joined ? math.max(last + 1, builtTo) : last + 1;
      return _buildAndMeasure(
        _scratchBuilds,
        _scratchRest,
        line: scrollOffset + correction,
      );
    }

    while (true) {
      final shift =
          endShift?.call() ??
          (revealing ? revealRangeShift() : _correctionFor(correction));
      // A reveal places the pins of this pass before it moves.
      computeActiveChains(revealing ? scrollOffset : scrollOffset + shift);
      var moved = _recoverActivePins(scrollOffset + correction) ?? fill(shift);
      // Once the range is full, so by all its rows and once for them.
      if (moved == null &&
          items.measuredCount != estimatedFrom &&
          _estimatesDrifted &&
          _mayReestimate(
            scrollOffset,
            again: estimatedFrom != measuredBefore,
          )) {
        estimatedFrom = items.measuredCount;
        moved = _reestimate(scrollOffset + correction);
      }
      if (moved == null) return correction;
      correction = heldCorrection(held) ?? correction + moved;
    }
  }

  // Moves the mounted children to their items' offsets when they [moved]
  // (measurements, a new layout or cross extent, an edit); otherwise
  // clears the last pass's pinning marks only.
  void _placeChildren({required bool moved}) {
    if (moved || _offsetsMovedPending) {
      _offsetsMovedPending = false;
      _placeMounted();
      return;
    }
    for (final i in _previousPinned) {
      if (itemChildren[i] case final c?) {
        pdOf(c)
          ..mainAxisOffset = items.offsetAt(i)
          ..isPinned = false
          ..pinnedAwayFromNatural = false;
      }
    }
  }

  // Builds and lays out the active pinned items measurements made active
  // after phase 1. Returns how far their measurements moved the row held at
  // [line], or null for no change.
  double? _recoverActivePins(double line) {
    _scratchMissingActive.clear();
    _scratchRest.clear();
    visitChains((i) {
      final c = itemChildren[i];
      if (c == null) {
        _scratchMissingActive.add(i);
      } else if (pdOf(c).keptAlive) {
        _leaveBucket(c);
        _scratchRest.add(i);
      }
    });
    return _buildAndMeasure(_scratchMissingActive, _scratchRest, line: line);
  }

  // Phase 6: reports this pass's geometry.
  void _reportGeometry(double paintExtent) {
    final total = items.totalExtent;
    recordReport();
    assert(() {
      _debugCorrections = 0;
      return true;
    }(), 'tracks correction chains in debug builds');
    geometry = SliverGeometry(
      // Rows stay where layout put them; only the extent the scroll view
      // sees eases ([MzExtentEasing]).
      scrollExtent:
          extentEasingState?.finish(
            scrollOffset: constraints.scrollOffset,
            remaining: constraints.remainingPaintExtent,
            total: total,
          ) ??
          total,
      paintExtent: paintExtent,
      cacheExtent: calculateCacheOffset(constraints, from: 0, to: total),
      maxPaintExtent: total,
      hitTestExtent: paintExtent,
      hasVisualOverflow:
          pinnedHeaders.isNotEmpty ||
          pinnedFooters.isNotEmpty ||
          total > constraints.remainingPaintExtent ||
          constraints.scrollOffset > 0 ||
          constraints.overlap > 0,
    );
    if (itemCount == 0 || !geometry!.visible) {
      _treeGuides?.pauseForOffscreen();
      disposePaintLayers(clearSections: true);
    }
    invalidateSliverChildSemanticsOnScroll(this);
    _transition?.start();
  }

  // ---- Geometry helpers (reveal) ---------------------------------------

  @override
  double childMainAxisPosition(covariant RenderBox child) =>
      pdOf(child).mainAxisOffset - constraints.scrollOffset;

  /// The child's natural scroll offset (where it scrolls, even while it is
  /// pinned, as for Flutter's pinned headers) less the extent of its enclosing
  /// pinned headers, as `RenderSliverMainAxisGroup` does, so a reveal lands it
  /// below them.
  ///
  /// The chain is walked on demand, O(depth).
  @override
  double? childScrollOffset(covariant RenderObject child) {
    final pd = pdOf(child);
    final i = pd.itemIndex;
    final natural = pd.isPinned && i >= 0 && i < items.length
        ? items.offsetAt(i)
        : pd.mainAxisOffset;
    return !compiledIndex.hasHeaders || i < 0 || i >= compiledIndex.itemCount
        ? natural
        : natural - chainExtentOver(compiledIndex.pinParentAt(i));
  }

  @override
  double childCrossAxisPosition(covariant RenderBox child) =>
      child.parentData is MzSliverParentData ? pdOf(child).crossAxisOffset : 0;

  /// Applies where [child] paints: its laid-out position, shifted by
  /// [paintedDelta] (a drag's displacement and a layout transition's slide).
  ///
  /// Hit testing ([hitTestChildren]) uses the same position.
  @override
  void applyPaintTransform(covariant RenderBox child, Matrix4 transform) {
    applyPaintTransformForBoxChild(child, transform);
    final pd = child.parentData;
    if (pd is! MzSliverParentData) return;
    final delta = paintedDelta(child, pd);
    if (delta != .zero) {
      transform.translateByDouble(delta.dx, delta.dy, 0, 1);
    }
  }

  /// Layout of item [index] as (main offset, main extent, cross offset,
  /// cross extent).
  @visibleForTesting
  (double, double, double, double) debugItemLayout(int index) => (
    items.offsetAt(index),
    items.extentAt(index),
    items.crossOffsetOf(index),
    items.crossExtentOf(index),
  );

  /// Number of full [MzSliverLayout.computeLayout] passes run so far.
  @visibleForTesting
  int debugFullLayouts = 0;

  /// Items the full layouts so far wrote one by one, plus the pieces of
  /// the ones whose places they computed ([MzItemPlaces]).
  @visibleForTesting
  int debugItemsLaidOut = 0;

  /// Item offsets moved so far by measurements of other items (applied
  /// changes and pending moves).
  @visibleForTesting
  int get debugOffsetsShifted => items.debugOffsetsShifted;

  /// Per-item layout arrays (offsets, extents, cross-axis offsets and
  /// extents) allocated so far.
  @visibleForTesting
  int get debugItemArraysAllocated => items.debugItemArraysAllocated;

  /// Children a hit test placed so far: worked out where they paint and
  /// where the pointer falls in them.
  @visibleForTesting
  int debugHitTestRowsPlaced = 0;

  /// Tight item constraints built so far.
  @visibleForTesting
  int debugItemConstraintsBuilt = 0;

  /// Active leading header and trailing footer per depth (-1 for
  /// none) from the last layout.
  @visibleForTesting
  (List<int>, List<int>) get debugActiveChains =>
      (List.of(activeHeaderByDepth), List.of(activeFooterByDepth));

  /// Total main-axis extent of all items.
  @visibleForTesting
  double get debugTotalExtent => items.totalExtent;

  @override
  bool paintsChild(covariant RenderObject child) {
    final pd = child.parentData;
    if (pd is! MzSliverParentData ||
        child is! RenderBox ||
        !identical(child.parent, this)) {
      return false;
    }
    // As paint: parked, kept-alive offstage, and not-yet-laid-out children,
    // the hidden drag source and zero-opacity ghosts are skipped.
    if (pd.itemIndex < 0 ||
        pd.keptAlive ||
        !isLaidOut(child) ||
        (_reorderPaint?.hides(pd) ?? false)) {
      return false;
    }
    if (pd.isPinned || transitionActive) return true;
    final mainPosition =
        pd.mainAxisOffset -
        constraints.scrollOffset +
        scrollMainDisplacement(pd);
    final extent = mainAxisExtentOf(child);
    return mainPosition + extent >= 0 &&
        mainPosition <= constraints.remainingPaintExtent;
  }

  MzSliverSemanticsResolver? _semantics;
  String? _semanticsId;

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final resolver = _semantics;
    if (resolver != null && !resolver.isDisabled && shouldResolveSemantics) {
      if (resolver.applyTo(
        config,
        MzSliverViewTarget(scopeId: _semanticsId),
        textDirection: _textDirection,
        preserveBoundary: true,
      )) {
        config
          ..isSemanticBoundary = true
          ..explicitChildNodes = true;
      }
    }
    recordSliverSemanticsBoundary(config);
  }

  /// Visits every laid-out child in the cache area, plus the pinned ones, like
  /// [RenderSliverMultiBoxAdaptor.visitChildrenForSemantics]: the viewport
  /// marks the ones outside the visible area hidden, and assistive technology
  /// moves to them by scrolling.
  ///
  /// Children kept alive outside the cache area are left out, as Flutter leaves
  /// out its keep-alive bucket.
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (geometry == null) return;
    final scrollOffset = constraints.scrollOffset;
    final paintExtent = geometry!.paintExtent;
    final cacheStart = constraints.cacheOrigin;
    final cacheEnd = cacheStart + constraints.remainingCacheExtent;
    final pinnedTopEnd = heldHeaderEnd(scrollOffset);
    final pinnedBottomStart = heldFooterStart(scrollOffset, paintExtent);
    for (final child in mountedChildren) {
      final pd = pdOf(child);
      // Like paint: a child this pass did not lay out may need layout, and
      // the held pinned items come last.
      if (!isLaidOut(child) || pd.isPinned) continue;
      final mainPosition = pd.mainAxisOffset - scrollOffset;
      final childEnd = mainPosition + mainAxisExtentOf(child);
      if (childEnd <= cacheStart || mainPosition >= cacheEnd) {
        continue;
      }
      // Exclude non-pinned children whose visible slice inside the sliver is
      // completely occluded behind active pinned headers (or preceding sliver
      // overlap) or active pinned footers, while preserving offscreen
      // cacheExtent children for assistive-technology scroll-into-view.
      if (pinnedTopEnd > 0 && childEnd > 0 && childEnd <= pinnedTopEnd + kEps) {
        continue;
      }
      if (pinnedBottomStart < paintExtent &&
          mainPosition < paintExtent &&
          mainPosition >= pinnedBottomStart - kEps) {
        continue;
      }
      visitor(child);
    }
    // Held pinned items paint over the rows that scroll under them, so
    // their nodes come after those rows' nodes, as in paint: assistive
    // technology (and the web, which stacks a later node over an earlier
    // one) then acts on the header at a point it covers, not the row under.
    for (var k = 0; k < pinnedCount; k++) {
      final child = itemChildren[pinnedInPaintOrder(k)];
      if (child != null && isLaidOut(child)) visitor(child);
    }
  }

  // ---- Hit testing -----------------------------------------------------

  @override
  bool hitTest(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final guides = _treeGuides;
    if (guides == null || !guides.guides.needsPointerHitTesting) {
      return super.hitTest(
        result,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      );
    }
    if (mainAxisPosition >= 0.0 &&
        mainAxisPosition < geometry!.hitTestExtent &&
        crossAxisPosition >= 0.0 &&
        crossAxisPosition < constraints.crossAxisExtent) {
      final childHit =
          hitTestChildren(
            result,
            mainAxisPosition: mainAxisPosition,
            crossAxisPosition: crossAxisPosition,
          ) ||
          hitTestSelf(
            mainAxisPosition: mainAxisPosition,
            crossAxisPosition: crossAxisPosition,
          );
      final hit = guides.hitTestAt(mainAxisPosition, crossAxisPosition);
      var addedRail = false;
      if (hit != null) {
        addedRail = guides.addRailHitEntryIfNeeded(result, hit);
        guides.addBodyHitEntry(result, hit);
      }
      if (childHit || addedRail) {
        result.add(
          SliverHitTestEntry(
            this,
            mainAxisPosition: mainAxisPosition,
            crossAxisPosition: crossAxisPosition,
          ),
        );
        return true;
      }
    }
    return false;
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final axis = paintAxisDirection;
    final scroll = constraints.scrollOffset;
    final ext = geometry!.paintExtent;
    // As paint clips a list that pins or sits under a preceding pinned sliver:
    // what that preceding sliver covers shows nothing of this list.
    if ((hasPinnedItems || constraints.overlap > 0) &&
        mainAxisPosition < constraints.overlap) {
      return false;
    }
    // The pointer in this sliver's paint coordinates, once for every
    // child.
    final Offset(dx: x, dy: y) = paintOrigin(
      axis,
      ext,
      mainAxisPosition,
      0,
      crossAxisPosition,
    );
    // In reverse paint order: held pinned items first, then the rows,
    // which overlap while they slide (a layout transition) or a drag
    // displaces them.
    for (var k = pinnedCount - 1; k >= 0; k--) {
      if (pinnedClippedAt(k, mainAxisPosition)) continue;
      final child = itemChildren[pinnedInPaintOrder(k)];
      if (child != null &&
          isLaidOut(child) &&
          _hitTestChild(result, x, y, child, axis, scroll, ext)) {
        return true;
      }
    }
    if (rowsClippedAt(x, y)) return false;
    for (var k = mountedChildren.length - 1; k >= 0; k--) {
      final child = mountedChildren[k];
      final pd = pdOf(child);
      if (!pd.isPinned &&
          isLaidOut(child) &&
          _hitTestChild(result, x, y, child, axis, scroll, ext)) {
        return true;
      }
    }
    return false;
  }

  // Hit tests [child] where it paints: its laid-out position plus
  // [paintedDelta], as [applyPaintTransform] reports it, against the
  // pointer at ([x], [y]) in this sliver's paint coordinates. A child the
  // pointer misses costs no allocation.
  bool _hitTestChild(
    SliverHitTestResult result,
    double x,
    double y,
    RenderBox child,
    AxisDirection resolvedAxis,
    double scrollOffset,
    double paintExtent,
  ) {
    final pd = pdOf(child);
    if (_reorderPaint?.hides(pd) ?? false) return false;
    final size = child.size;
    final main = pd.mainAxisOffset - scrollOffset;
    final cross = pd.crossAxisOffset;
    var (left, top) = switch (resolvedAxis) {
      .down => (cross, main),
      .up => (cross, paintExtent - main - size.height),
      .right => (main, cross),
      .left => (paintExtent - main - size.width, cross),
    };
    final delta = paintedDelta(child, pd);
    if (delta != .zero) {
      left += delta.dx;
      top += delta.dy;
    }
    final localX = x - left;
    final localY = y - top;
    if (localX < 0 ||
        localX >= size.width ||
        localY < 0 ||
        localY >= size.height) {
      return false;
    }
    assert(++debugHitTestRowsPlaced > 0, 'a debug count');
    return BoxHitTestResult.wrap(result).addWithOutOfBandPosition(
      paintOffset: Offset(left, top),
      hitTest: (r) => child.hitTest(r, position: Offset(localX, localY)),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('data', _data))
      ..add(DiagnosticsProperty('sliverLayout', _layout))
      ..add(IntProperty('item count', itemCount))
      ..add(IntProperty('mounted children', itemChildren.length))
      ..add(IntProperty('parked children', _parked.length, defaultValue: 0))
      ..add(IntProperty('pinned chain depth', pinnedHeaders.length))
      ..add(DoubleProperty('totalExtent', items.totalExtent))
      ..add(debugFlag('reorder', value: _reorderPaint != null))
      ..add(
        debugFlag(
          'pinChainSlidesIntoSibling',
          value: _pinChainSlidesIntoSibling,
        ),
      )
      ..add(
        FlagProperty(
          'clipRowsAtPinnedEdges',
          value: _clipRowsAtPinnedEdges,
          defaultValue: true,
          ifFalse: 'unclippedRowsAtPinnedEdges',
        ),
      )
      ..add(debugFlag('scrollAnchoring', value: scrollAnchoring))
      ..add(debugSetting('extentEasing', _extentEasing))
      ..add(EnumProperty('textDirection', _textDirection))
      ..add(debugSetting('skeleton', _skeleton))
      ..add(debugSetting('sectionDecoration', _sectionDecoration))
      ..add(debugSetting('sectionSpacing', _sectionSpacing))
      ..add(debugSetting('treeGuides', _treeGuides?.guides));
    _transition?.debugFillProperties(properties);
  }

  @override
  List<DiagnosticsNode> debugDescribeChildren() => [
    for (final index in itemChildren.keys.toList()..sort())
      itemChildren[index]!.toDiagnosticsNode(
        name: 'child with index $index',
        style: isKeptAliveOffstage(itemChildren[index]!) ? .offstage : null,
      ),
    for (final child in _parked)
      child.toDiagnosticsNode(name: 'parked child', style: .offstage),
    if (_proxyPortal case final portal?)
      portal.toDiagnosticsNode(name: 'proxy portal', style: .offstage),
  ];
}
