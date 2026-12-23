// ignore_for_file: cascade_invocations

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

// Maximum consecutive zero-extent items built or filled in a single layout
// pass, preventing an O(N) mount storm on 0-extent layouts or measured runs.
const int _kMaxZeroExtentItems = 256;

// Maximum consecutive zero-extent items probed before concluding the remaining
// unmeasured/unread items also have zero extent.
const int _kMaxZeroExtentProbe = 512;

// Fallback estimate for unmeasured items when bootstrap sampling finds only
// zero-extent items and no declared or layout estimate exists.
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
    required TickerProvider vsync,
    required MzSliverChildDelegate data,
    required MzSliverLayout layout,
    bool pinChainSlidesIntoSibling = false,
  }) : _vsync = vsync,
       _data = data,
       _layout = layout,
       _pinChainSlidesIntoSibling = pinChainSlidesIntoSibling;

  /// Builds and drops the item children; see [MzSliverChildManager].
  final MzSliverChildManager childManager;

  /// The [TickerProvider] of the layout transition: the list's [State],
  /// whose tickers follow the [TickerMode] at the list, as
  /// [RenderAnimatedSize.vsync].
  TickerProvider get vsync => _vsync;
  TickerProvider _vsync;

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

  /// What a reorder drag paints, while the list's reorder is on: made by the
  /// list's reorder engine (`MzReorderEngine.paintOf`), null for a list that
  /// does not reorder.
  ///
  /// Dropping it puts every item back where layout places it.
  MzSliverReorderPaint? get reorderPaint => _reorderPaint;
  MzSliverReorderPaint? _reorderPaint;
  set reorderPaint(MzSliverReorderPaint? value) {
    if (identical(_reorderPaint, value)) return;
    _reorderPaint?.dispose();
    _reorderPaint = value;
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

  /// New items `[spliceStart, _spliceEnd)` need layout after index edits; items
  /// outside hold the last layout's values, the tail unshifted.
  ///
  /// `spliceStart < 0` when nothing is pending.
  int spliceStart = -1;
  int _spliceEnd = -1;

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

  /// Caps [last] after at most [_kMaxZeroExtentItems] consecutive zero-extent
  /// items from [first] when [last] itself sits in an unbounded zero-extent
  /// tail; positive-extent items at [last] are preserved so callers can skip
  /// interior zero plateaus without hiding trailing content.
  int capZeroExtentEnd(int first, int last) {
    if (last - first < _kMaxZeroExtentItems ||
        (last >= 0 && last < itemCount && items.extentAt(last) > 0)) {
      return last;
    }
    var zeros = 0;
    for (var i = first; i <= last; i++) {
      if (items.extentAt(i) > 0) {
        zeros = 0;
      } else if (++zeros > _kMaxZeroExtentItems) {
        return i - 1;
      }
    }
    return last;
  }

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

  /// Reads the items from [first] to [last] that the index has not read yet
  /// ([MzSliverIndex.unread]) and takes the index that holds them; returns
  /// whether it read any.
  ///
  /// Outside layout, the caller asks for one.
  bool readItems(int first, int last);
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
    _indexItems();
  }

  /// Applies all configuration properties from [widget] and [direction] in
  /// one pass (replacing the 14-setter cascade in `RawMzSliver`).
  void updateFrom(RawMzSliver widget, TextDirection direction) {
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
    final transition = list.layoutTransition;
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
    assert(
      list.skeleton == null || list.pacing?.skeleton == null,
      'Specify skeleton on MzMountPacing or MzSliver, not both',
    );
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
    // rows on every build: one call each, O(rows shown).
    bool kindChanged(int i) {
      final next = value.kindOf(i);
      final prev = index.kindAt(i);
      if (next == prev) return false;
      // The index stores no level for plain items (itemAt(level)); compare
      // against the previous delegate when both sides are plain items.
      if (next.isItem && prev.isItem) return next != old.kindOf(i);
      return true;
    }

    final changed =
        value.structureChanged(old) ||
        itemChildren.keys.any(
          (i) =>
              i < math.min(value.childCount, index.itemCount) &&
              index.isRead(i) &&
              (kindChanged(i) ||
                  value.extentOf(i) != index.declaredExtentAt(i)),
        );
    // Read from the previous layout, so before the data swap.
    final versionChanged = value.dataVersion != old.dataVersion;
    if (changed) {
      if (_anchor != null) {
        _anchor!.record();
      } else if (versionChanged && items.measuredCount > 0) {
        recordReestimateAnchor();
      } else {
        clearReestimateAnchor();
      }
    }
    _data = value;
    _treeGuides?.onDataChanged(value.childCount);
    if (!changed) {
      if (_treeGuides != null && _treeInfoChanged(old, value)) {
        markNeedsPaint();
      }
      return;
    }
    _rowsAnnounced = versionChanged;
    _indexItems(compiledIndex);
    _rowsAnnounced = false;
    layoutDirty = true;
    spliceStart = -1;
    markNeedsLayout();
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
    spliceStart = -1;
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

  // Notes items `[start, start + count)` for the next layout to lay out
  // again, with the range still pending.
  void _relayoutRange(int start, int count) {
    final end = start + count;
    if (spliceStart < 0) {
      spliceStart = start;
      _spliceEnd = end;
    } else {
      spliceStart = math.min(spliceStart, start);
      _spliceEnd = math.max(_spliceEnd, end);
    }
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
      clearReestimateAnchor();
      _transition?.capture();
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
    _removeMounted(child);
    pd
      ..keptAlive = true
      ..isPinned = false
      ..pinnedAwayFromNatural = false
      ..releaseDragLayers();
    _keptAlive.insert(_lowerBoundByItem(_keptAlive, index), child);
    _parkedSinceLayout.add(child);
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
    final flags = compiledIndex.flagsAt(index);
    if (_layout.itemExtent case final fixed? when flags == 0) return fixed;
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
  // measured items (when above 0), else of the declared extents of the
  // items read so far (the list's own index reads its items as they
  // show), else the
  // layout's [MzSliverLayout.estimatedItemExtent], else the average of
  // the measured headers and footers, else of the declared extents of
  // the headers and footers read so far, else 0.
  //
  // Rounded to 1/64 px, so measured rows correct the estimate by exact
  // amounts: once every row is measured, the scroll extent is exactly the
  // sum of their extents, without rounding noise.
  double? get _declaredItemAverage =>
      _readItemsDeclared > 0 && _readItemsDeclaredSum > 0
      ? _readItemsDeclaredSum / _readItemsDeclared
      : null;

  double? get _declaredPinnedAverage =>
      _readPinnedDeclared > 0 && _readPinnedDeclaredSum > 0
      ? _readPinnedDeclaredSum / _readPinnedDeclared
      : null;

  double get _itemEstimateNow {
    // Measured items with no extent (a row that builds nothing) are no
    // estimate for the rest: at 0 every item not measured would fit in the
    // view, and a layout would build them all.
    final measured = items.averageMeasuredItem;
    if ((measured == 0 && items.measuredItemCount >= _kMaxZeroExtentProbe) ||
        (measured == null &&
            _readItemsDeclared >= _kMaxZeroExtentProbe &&
            _readItemsDeclaredSum == 0)) {
      return 0;
    }
    final estimate =
        (measured != null && measured > 0 ? measured : null) ??
        _declaredItemAverage ??
        _layout.estimatedItemExtent ??
        items.averageMeasuredAnyPinned ??
        _declaredPinnedAverage ??
        ((measured != null || _readItemsDeclared > 0) &&
                _layout.itemExtent == null
            ? _kZeroExtentFallback
            : 0.0);
    return _px64(estimate);
  }

  // Whether [MzItemExtents.estimates] hold an average of measured items.
  bool _itemEstimateMeasured = false;

  // Sets the estimates of the items, headers and footers neither measured
  // nor declared ([MzItemExtents.estimates]) from the rows measured, the
  // item estimate unless [keepItem] and it is an average of measured
  // items. The places read them as they place ([MzItemPlaces]).
  void _setEstimates({bool keepItem = false}) {
    final estimates = items.estimates;
    if (!(keepItem && _itemEstimateMeasured)) {
      estimates[0] = _itemEstimateNow;
      _itemEstimateMeasured = items.averageMeasuredItem != null;
    }
    estimates[1] = _pinnedEstimate(header: true);
    estimates[2] = _pinnedEstimate(header: false);
    // A header that scrolls takes the app's header estimate, as one that
    // pins does, else an item's.
    estimates[3] = _layout.estimatedHeaderExtent ?? estimates[0];
  }

  // Whether the averages of the measured or declared rows moved more than
  // [_kEstimateDrift] away from the estimates, so the rows not measured or
  // read yet should be estimated again: the first sample (or the layout's
  // estimate) was no good guess for the rows.
  bool get _estimatesDrifted {
    final estimates = items.estimates;
    bool drifted(double? average, int kind) =>
        average != null &&
        (average - estimates[kind]).abs() > _kEstimateDrift * estimates[kind];
    return drifted(items.averageMeasuredItem ?? _declaredItemAverage, 0) ||
        drifted(items.averageMeasuredHeader ?? _declaredPinnedAverage, 1) ||
        drifted(items.averageMeasuredFooter ?? _declaredPinnedAverage, 2);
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

  // How far [place] moves the first row this layout keeps, else the row
  // at [scrollOffset]. At the start of the list nothing lies above it to
  // correct into, and a negative move never pulls [scrollOffset] below zero.
  double _anchorMove(double scrollOffset, void Function() place) {
    if (scrollOffset <= 0) {
      place();
      return 0;
    }
    final kept = items.keptRows;
    var anchor = -1;
    var visibleFallback = -1;
    for (final i in kept) {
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
          : firstItemIntersecting(scrollOffset);
    }
    final before = items.offsetAt(anchor);
    place();
    final delta = items.offsetAt(anchor) - before;
    return delta < -scrollOffset ? -scrollOffset : delta;
  }

  // Notes the mounted rows that the previous layout laid out and whose
  // places reach into `[start, end)`: the rows this layout keeps
  // ([MzItemExtents.keptRows]).
  void _keepRows(double start, double end) {
    final kept = items.keptRows..clear();
    for (final child in mountedChildren) {
      final i = _itemOf(child);
      if (!child.hasSize || i >= items.length) continue;
      final top = items.offsetAt(i);
      if (top < end && top + items.extentAt(i) > start) kept.add(i);
    }
  }

  // Before a full layout, builds and measures one item and one header or
  // footer without a declared extent, for each kind none of whose items
  // is measured yet, so [extentOf] estimates the items not laid out yet
  // from an item of their own kind: a short group header is no estimate
  // for its rows. A layout with an [MzSliverLayout.estimatedItemExtent]
  // (an [MzSliverLayout.estimatedHeaderExtent]) gives the items' (the
  // headers' and footers') estimate itself.
  //
  // The measurements stay cached, so this builds an item on the first
  // layout only (and again only after every measurement of a kind is
  // dropped).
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
      items.record(index, mainAxisExtentOf(child));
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
    var index = compiledIndex;
    var probe = index.firstUndeclaredUnpinned(from);
    // An unread item may be a header, or declare its extent. Read them
    // alone, a group's headers, then its first row: a row that is no
    // sample ends the search, and the items measure as they show (reading
    // on would read every item).
    while (probe >= 0 && !index.isRead(probe)) {
      if (!readItems(probe, probe)) break;
      index = compiledIndex;
      final opensGroup = index.kindAt(probe).isHeader;
      probe = index.firstUndeclaredUnpinned(from);
      if (!opensGroup) break;
    }
    return probe >= 0 && index.isRead(probe) ? probe : -1;
  }

  // Runs [MzSliverLayout.computeLayout] over every item, with the
  // estimates set first ([_setEstimates]).
  //
  // With [keepEstimate] (a new data, layout or cross extent), items not
  // measured yet keep the estimate of measured items they had: a new
  // average moves the rows the user sees with no scroll correction, so
  // only [_reestimate], which corrects the scroll, adopts one.
  //
  // With [keepPlaces] (only the constraints changed, over the items of the
  // last full layout), the estimates stay as they are, and places the
  // layout computes ([MzItemPlaces]) keep their pieces and take the new
  // cells: a resize costs the pieces, not the items, for a list and any
  // grid. Returns whether the layout laid every item (or piece) out, kept
  // pieces aside.
  bool _computeLayout({bool keepEstimate = false, bool keepPlaces = false}) {
    items.invalidateRangeBounds();
    if (!keepPlaces) _setEstimates(keepItem: keepEstimate);
    final layout = _layout;
    // Every offset is written anew: a pending move or placement is moot.
    final kept = keepPlaces ? items.places : null;
    if (items.deferred != null && items.keptRows.isNotEmpty) {
      items.placeThrough(items.keptRows.reduce(math.max));
    }
    items
      ..dropShift(keepPlaces: keepPlaces, clearSlack: items.keptRows.isEmpty)
      ..totalExtent = layout.computeLayout(
        constraints: constraints,
        textDirection: _textDirection,
        itemCount: itemCount,
        items: this,
        sink: items,
      );
    // Computed places ([MzItemPlaces]) lay out their pieces, unless kept.
    final laidOut = kept != null
        ? 0
        : items.places?.pieces ?? items.placedBefore;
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

  // Adopts the index of [data], replacing [old] (null for the first).
  // Per-frame work reads only its typed arrays, never the delegate.
  void _indexItems([MzSliverIndex? old]) {
    // Made from the delegate's public answers ([MzSliverIndex.of]):
    // uniform items or items read as they show ([readItems]) cost O(1)
    // here; other delegates' items are read once each now. For a flat
    // [MzListLayout] with an `itemExtentBuilder` and no `itemKindBuilder`,
    // every item is a plain top-level row so extents can be read lazily too.
    final data = _data;
    final lazyListExtents =
        _layout is MzListLayout &&
        data is MzSliverChildBuilderDelegate &&
        !data.uniformItems &&
        !data.tellsSections &&
        data.itemKindBuilder == null &&
        data.childCount > 4096;
    _adoptCompiledIndex(
      lazyListExtents
          ? MzSliverIndex.unread(data.childCount)
          : MzSliverIndex.of(data),
      old,
    );
    _clearSpacing();
    _unseenIndex = true;
  }

  // Whether no layout reported its geometry since the [compiledIndex] was
  // adopted: its offsets before the items it reads are estimates nobody
  // saw, so reading moves no row the user sees (the anchor of a data
  // change, else the scroll offset, holds the view).
  bool _unseenIndex = false;

  // The plain items, and the headers and footers, the list's own index
  // read with a declared extent, and their sums: the estimate of the
  // items not read yet ([_itemEstimateNow]). Kept through new data, as an
  // estimate is (the next data's items are most likely alike).
  int _readItemsDeclared = 0;
  double _readItemsDeclaredSum = 0;
  int _readPinnedDeclared = 0;
  double _readPinnedDeclaredSum = 0;

  // Adopts the tables of a compiled [MzSliverIndex], read-only.
  void _adoptCompiledIndex(MzSliverIndex pre, MzSliverIndex? old) {
    final n = pre.itemCount;
    assert(
      n == itemCount,
      'MzSliver: index item count does not match delegate.',
    );
    // Discard any pending deferred placement from the old index in O(1);
    // keep computed [_places] intact until the next layout pass replaces them.
    if (items.deferred != null) items.dropShift();
    if (_rowsAnnounced) {
      _readItemsDeclared = 0;
      _readItemsDeclaredSum = 0;
      _readPinnedDeclared = 0;
      _readPinnedDeclaredSum = 0;
    }
    // The layout puts them back if they stay outside the cache area.
    while (_keptAlive.isNotEmpty) {
      _unbucket(_keptAlive.length - 1);
    }
    _takeIndex(pre);

    _remapMeasurements(old);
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

  @override
  bool readItems(int first, int last) {
    final index = compiledIndex;
    if (!index.hasUnread || first > last) return false;
    final data = _data;
    final result = index.readItems(
      first,
      last,
      kindOf: data.kindOf,
      extentOf: data.extentOf,
      sectionOf: data.sectionOf,
      sectionEndOf: data.sectionEndOf,
    );
    if (result == null) return false;
    if (result.footerUnplaced) {
      // A footer that pins, without the delegate's section ends: read
      // every item once, so that each footer pins while its section shows.
      _takeRead(index, MzSliverIndex.compileDelegate(data), 0, itemCount);
      return true;
    }
    _takeRead(index, result.index, result.start, result.end - result.start);
    return true;
  }

  // Takes [read], made from [index] by reading the items from [start]
  // ([count] of them): every item keeps its index, child and measurement.
  void _takeRead(
    MzSliverIndex index,
    MzSliverIndex read,
    int start,
    int count,
  ) {
    // Only the items read now change (one read before keeps its kind, one
    // still unread stays a plain item): the walk skips the unread ones a
    // range at a time, so it costs the items read, not the span from the
    // section head the read started at.
    final sample =
        _pinnedSample < 0 &&
        items.measuredHeaderCount == 0 &&
        items.measuredFooterCount == 0;
    for (var i = start; i < start + count; i++) {
      final unread = read.unreadEnd(i);
      if (unread > i) {
        i = unread - 1;
        continue;
      }
      assert(++debugItemsReadWalked > 0, 'a debug count');
      if (index.isRead(i)) continue;
      final now = read.flagsAt(i);
      // The declared extents read are the estimate of the items not read
      // yet ([_itemEstimateNow]).
      final declared = read.declaredAt(i);
      if (declared.isNaN) {
        // The first header or footer read while none is measured: measured
        // before the next layout, as [_bootstrapMeasure] measures one of
        // the index it has, so the others are estimated from it.
        if (sample && now != 0 && _pinnedSample < 0) _pinnedSample = i;
      } else if (now == 0 && !read.isBoundary(i)) {
        _readItemsDeclared++;
        _readItemsDeclaredSum += declared;
      } else {
        _readPinnedDeclared++;
        _readPinnedDeclaredSum += declared;
      }
      // A measured item that is a header or a footer counts as one now.
      final value = i < items.rowLength ? items.measuredAt(i) : double.nan;
      final was = index.flagsAt(i);
      if (value.isNaN || was == now) continue;
      items
        ..unbin(was, value)
        ..bin(now, value);
    }
    _takeIndex(read);
    if (_spacingOf.isNotEmpty &&
        _sectionSpacing != null &&
        isSectionSpacingBuilder(_sectionSpacing!)) {
      _invalidateSpacingForRead(index, read, start, count);
    }
    // Their kinds and declared extents lay them out again.
    if (!layoutDirty) _relayoutRange(start, count);
    _readFrom = index;
    try {
      onIndexReplaced?.call(index, childManager.mountedKeyOf);
    } finally {
      _readFrom = null;
    }
  }

  void _clearSpacing() {
    _spacingOf.clear();
    _spacingDirty = false;
    _staleSpacingCount = 0;
  }

  void _invalidateSpacingForRead(
    MzSliverIndex oldIndex,
    MzSliverIndex read,
    int start,
    int count,
  ) {
    void dropUp(MzSliverIndex idx, int h) {
      for (var cur = h; cur >= 0; cur = idx.sectionParentAt(cur)) {
        if (_spacingOf.remove(cur) case final e?
            when !identical(e.by, _sectionSpacing) &&
                --_staleSpacingCount <= 0) {
          _spacingDirty = false;
        }
      }
    }

    final starts = oldIndex.sectionIndices;
    final k = mzLowerBound(starts, start);
    if (k > 0) dropUp(oldIndex, starts[k - 1]);
    for (var j = k; j < starts.length && starts[j] < start + count; j++) {
      dropUp(oldIndex, starts[j]);
    }
    if (start < read.itemCount) dropUp(read, read.sectionParentAt(start));
  }

  // A header or footer [readItems] read while none was measured, to be
  // measured before the next layout ([_resolveFreshness]); -1 for none.
  int _pinnedSample = -1;

  // The index [readItems] read the [compiledIndex] from, while it tells
  // [onIndexReplaced]: every row kept its index ([indexOfRowFrom]).
  MzSliverIndex? _readFrom;

  // Reads the unread items ([MzSliverIndex.unread]) this pass shows: the
  // cache area at the scroll offset and the item a pending reveal places,
  // again as long as reading moves the items. Returns how far reading
  // moved the first item shown (null when nothing was read).
  double? _readShown() {
    if (!compiledIndex.hasUnread || itemCount == 0) return null;
    final scrollOffset = constraints.scrollOffset;
    final shown = firstItemIntersecting(scrollOffset);
    final before = items.offsetAt(shown);
    final declaredBefore = _readItemsDeclared + _readPinnedDeclared;
    var read = false;
    for (;;) {
      final start = scrollOffset + constraints.cacheOrigin;
      final readFirst = firstItemIntersecting(start);
      var changed = readItems(
        readFirst,
        capZeroExtentEnd(
          readFirst,
          lastItemIntersecting(start + constraints.remainingCacheExtent),
        ),
      );
      if (pendingRevealItem case final item? when item < itemCount) {
        changed = readItems(item, item) || changed;
      }
      if (!changed) break;
      read = true;
      _resolveFreshness();
      if (_readItemsDeclared >= _kMaxZeroExtentProbe &&
          _readItemsDeclaredSum == 0 &&
          items.averageMeasuredItem == null &&
          items.estimates[0] > 0) {
        if (items.places != null) {
          _setEstimates();
        } else {
          _computeLayout();
        }
        break;
      }
    }
    if (read &&
        _readItemsDeclared + _readPinnedDeclared != declaredBefore &&
        items.averageMeasuredItem == null &&
        (_unseenIndex || _estimatesDrifted)) {
      if (items.places != null) {
        _setEstimates();
      } else {
        _computeLayout();
      }
      if (_unseenIndex && compiledIndex.hasUnread) {
        final start = scrollOffset + constraints.cacheOrigin;
        final readFirst = firstItemIntersecting(start);
        if (readItems(
          readFirst,
          capZeroExtentEnd(
            readFirst,
            lastItemIntersecting(start + constraints.remainingCacheExtent),
          ),
        )) {
          _resolveFreshness();
          if (items.places != null) {
            _setEstimates();
          } else {
            _computeLayout();
          }
        }
      }
    }
    if (!read || scrollOffset <= 0) return null;
    final delta = items.offsetAt(shown) - before;
    return delta < -scrollOffset ? -scrollOffset : delta;
  }

  // Reads the mounted items not read yet ([MzSliverIndex.unread]), a run of
  // consecutive ones at a time (the pinned items far from the rows read
  // apart); returns whether it read any.
  bool _readMounted() {
    var read = false;
    var k = 0;
    while (k < mountedChildren.length) {
      final first = _itemOf(mountedChildren[k]);
      var last = first;
      while (++k < mountedChildren.length &&
          _itemOf(mountedChildren[k]) == last + 1) {
        last++;
      }
      if (readItems(first, last)) read = true;
    }
    return read;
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

  /// Where the row at [index] of [previous] is in this list's index: at its
  /// index when the list only read items since [previous], else by [key]
  /// through the delegate's key lookup.
  ///
  /// A mounted row the lookup does not place stays at its index while the data
  /// builds its key there ([MzSliverChildManager.keepsRowAt]), as the element
  /// keeps it. Null when the row is gone, or cannot be told apart from another
  /// (no key or no lookup).
  @internal
  int? indexOfRowFrom(MzSliverIndex? previous, int index, Key? key) {
    final now = compiledIndex;
    if (identical(previous, now) || identical(previous, _readFrom)) {
      return index;
    }
    final lookup = _data.findChildIndexCallback;
    if (key == null || lookup == null) return null;
    if (lookup(key) case final j?) return j >= 0 && j < itemCount ? j : null;
    return childManager.mountedKeyOf(index) == key &&
            childManager.keepsRowAt(index)
        ? index
        : null;
  }

  // Moves the measured extents of the old index's items to the new ones
  // ([compiledIndex]): the mounted rows keep theirs, each keyed one where
  // its key is now ([MzSliverChildDelegate.findChildIndexCallback]), the
  // others at their index, as the element moves them. The rows that are
  // not mounted keep theirs at their index as estimates when the change
  // was not announced (a new item count with the same
  // [MzSliverChildDelegate.dataVersion], such as a page appended), and
  // take estimates again until they lay out after a new data version
  // ([_rowsAnnounced]), as a [RenderSliverList] keeps only the sizes of
  // its children; the estimates then come from the mounted rows and the
  // rows measured from now on.
  //
  // The keys come from the mounted rows ([MzSliverChildManager.mountedKeyOf],
  // still at the old index's items), so a change costs at most one
  // [MzSliverChildDelegate.findIndexByKey] call per mounted row.
  //
  // A pinned item whose declared extent changed loses its measurement: the
  // new declaration replaces it as the estimate until it is laid out.
  void _remapMeasurements(MzSliverIndex? old) {
    final n = compiledIndex.itemCount;
    if (old == null || items.rowLength == 0) {
      items
        ..resetRows(n)
        ..clearSums();
      return;
    }
    final lookup = _data.findChildIndexCallback;
    // Where the keyed row mounted at [i] goes, by the element's lookup of
    // its key ([MzSliverChildManager.indexOfMountedKey]). One the lookup
    // does not place stays at [i] while the data builds its key there, as
    // the element keeps it ([MzSliverChildManager.keepsRowAt]).
    final mounted = _scratchRemeasured..clear();
    for (final i in itemChildren.keys) {
      if (i < 0 || i >= items.rowLength) continue;
      final value = items.measuredAt(i);
      if (!value.isNaN) mounted.add((i, value));
    }
    mounted.sort((a, b) => a.$1.compareTo(b.$1));
    if (!_rowsAnnounced) {
      items.keepRows(n, old);
    } else {
      items
        ..resetRows(n)
        ..clearSums();
    }
    for (final (i, value) in mounted) {
      final key = lookup == null ? null : childManager.mountedKeyOf(i);
      final j = key != null
          ? (childManager.indexOfMountedKey(i) ??
                (childManager.keepsRowAt(i) ? i : -1))
          : i;
      if (j < 0 || j >= n) continue;
      // Not read yet, so counted as a plain item: a header's or a footer's
      // extent is no plain item's estimate. It measures again as it lays
      // out.
      if (old.flagsAt(i) != 0 && !index.isRead(j)) continue;
      final flags = index.flagsAt(j);
      if (flags != 0) {
        final declared = index.declaredAt(j);
        if (!declared.isNaN && declared != old.declaredAt(i)) continue;
      }
      final previous = items.measuredAt(j);
      if (!previous.isNaN) items.unbin(flags, previous);
      items
        ..moveMeasured(j, value)
        ..bin(flags, value);
    }
    mounted.clear();
  }

  // Scratch list of [_remapMeasurements]: the measured mounted rows.
  final List<(int, double)> _scratchRemeasured = <(int, double)>[];

  // Whether the delegate being adopted announced its change: a new
  // [MzSliverChildDelegate.dataVersion] ([_remapMeasurements]).
  bool _rowsAnnounced = false;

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
    if (_reorderPaint != null) pd.resetDrag();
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
        if (_reorderPaint != null) pd.resetDrag();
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
    } else {
      _releaseItemChild(oldIndex, child);
      if (oldIndex != newIndex) _mountedSorted = false;
    }
    itemChildren[newIndex] = child;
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
    if (child.parentData case final MzSliverParentData pd) {
      pd.releaseDragLayers();
    }
    if (index < 0) {
      _parked.remove(child);
    } else {
      if (identical(itemChildren[index], child)) itemChildren.remove(index);
      _leaveBucket(child);
      _removeMounted(child);
    }
    dropChild(child);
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

  // Every child: the mounted ones, then the parked and the kept-alive
  // ones, which stay attached as `RenderSliverMultiBoxAdaptor`'s
  // keep-alive bucket does.
  Iterable<RenderBox> get _children => mountedChildren
      .followedBy(_parked)
      .followedBy(_keptAlive)
      .followedBy([?_proxyPortal]);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _treeGuides?.attach();
    for (final child in _children) {
      child.attach(owner);
    }
    if (owner.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  void _resetTransient() {
    cancelReveal();
    stopScrollEndWait();
    _anchor?.clear();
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
    for (final child in _children) {
      child.detach();
    }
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
    _reorderPaint?.dispose();
    _transition = null;
    _treeGuides = null;
    _reorderPaint = null;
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
    _children.forEach(dropChild);
    mountedChildren.clear();
    _parked.clear();
    _keptAlive.clear();
    itemChildren.clear();
    _proxyPortal = null;
    disposeSectionPainters();
    disposePaintLayers();
    super.dispose();
  }

  @override
  void redepthChildren() => _children.forEach(redepthChild);

  @override
  void visitChildren(RenderObjectVisitor visitor) => _children.forEach(visitor);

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

  // Records [child]'s extent as item [index]'s measurement, including one
  // that matches the estimate (the running average counts every measured
  // item), and queues a changed extent in [_scratchPendingDeltas].
  void _recordMeasured(int index, RenderBox child) {
    final measured = mainAxisExtentOf(child);
    final was = items.measuredAt(index);
    if (was != measured) items.record(index, measured);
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

  // Builds [builds] in one build scope and lays out [builds] and any already
  // built [extra] restored from the keep-alive bucket.
  double? _buildAndMeasure(List<int> builds, {List<int>? extra}) {
    if (builds.isNotEmpty) {
      _inBuild(() => childManager.batchUpdate(builds: builds));
    }
    _scratchPendingDeltas.clear();
    final isVertical = constraints.axis == .vertical;
    for (final index in extra == null ? builds : builds.followedBy(extra)) {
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
        : _applyHeightDeltas(_scratchPendingDeltas, constraints.scrollOffset);
  }

  // Moves every mounted child to its item's offsets and clears its
  // pinning mark; with [keepPinned], children pinned this pass stay.
  void _placeMounted({bool keepPinned = false}) {
    for (final child in mountedChildren) {
      final pd = pdOf(child);
      if (keepPinned && pd.isPinned) continue;
      final index = pd.itemIndex;
      pd
        ..mainAxisOffset = items.offsetAt(index)
        ..crossAxisOffset = items.crossOffsetOf(index)
        ..isPinned = false
        ..pinnedAwayFromNatural = false;
    }
  }

  @override
  void performLayout() {
    if (mzSliverCounters case final counters?) counters.layouts++;
    while (!_layOutOnce()) {}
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

    final listed = mountedChildren.followedBy(_keptAlive);
    return itemChildren.length == mountedChildren.length + _keptAlive.length &&
        !_children.any((c) => !identical(c.parent, this)) &&
        !listed.any(
          (c) => _itemOf(c) < 0 || !identical(itemChildren[_itemOf(c)], c),
        ) &&
        !_keptAlive.any((c) => !pdOf(c).keptAlive) &&
        !_parked.any((c) => _itemOf(c) >= 0 || mountedChildren.contains(c)) &&
        (!_mountedSorted || sorted(mountedChildren)) &&
        sorted(_keptAlive);
  }

  // One layout pass, in phases. Returns false when the pass must run
  // again (rows to read), true when it is done: it reported its geometry
  // or asked the viewport for a scroll correction.
  //
  // A correction is decided in one place per phase, the first source that
  // applies winning, and asked once: the viewport then lays the list out
  // again at the corrected offset, as [RenderSliverList] asks when a
  // child before the viewport measures differently.
  //
  // Where a correction comes from, by phase (first that applies wins):
  //
  //  * before building ([_correctionBeforeBuild]): the anchor a data
  //    change recorded; rows read above the first row shown; a reveal's
  //    first move; extent easing's far jump;
  //  * after measuring ([_measureAndPlace]): the anchor held across a
  //    data change; the list's end, for a pass laid out from it; else
  //    every move the rows measured in this pass made (above the view,
  //    filled in, re-estimated, pinned rows recovered);
  //  * before reporting: a reveal's last move; the end of the scroll
  //    range moving up.
  bool _layOutOnce() {
    final scrollOffset = constraints.scrollOffset;

    // Phase 0: the geometry follows the data, layout and cross extent, and
    // the rows the pass shows are read.
    _beginPass();
    var offsetsRecomputed = _resolveFreshness();
    // A reveal asked for an item past the items, with the data this pass
    // lays out, before the pass reads the items it shows.
    adoptRevealItem();
    final readMove = _readShown();
    if (readMove != null) offsetsRecomputed = true;

    // Phase 1: a correction before any row builds at the old offset.
    final easing = extentEasingState;
    final (:correction, :pinEnd) = _correctionBeforeBuild(readMove, easing);
    if (_correct(correction)) {
      // The corrected pass must still move mounted children to the
      // offsets this pass recomputed.
      _offsetsMovedPending |= offsetsRecomputed;
      return true;
    }

    // Phases 2 to 4: build, measure and place the rows and the pins.
    final (:pending, :revealing) = _measureAndPlace(
      scrollOffset,
      pinEnd: pinEnd,
      easing: easing,
      offsetsRecomputed: offsetsRecomputed,
    );
    if (!revealing) {
      final bounded = correctionWithinRange(pending);
      if (bounded.abs() > kEps && _correct(bounded)) {
        easing?.corrected(bounded);
        return true;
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

    // Rows that measuring brought into the cache area may not be read yet
    // ([MzSliverIndex.unread]): read, the pass lays them out by their kinds.
    if (compiledIndex.hasUnread && _readMounted()) return false;

    // Phase 6: the last correction, else the geometry. Rows measured in
    // this pass moved the end up past a position this frame's corrections
    // moved, which the physics no longer clamp.
    final last = revealing ? revealCorrection() : 0.0;
    if (_correct(last != 0 ? last : rangeEndCorrection())) return true;
    _unseenIndex = false;
    _reportGeometry(paintExtent);
    return true;
  }

  // Phase 1: the correction a pass asks for before any row builds at the
  // old offset, and whether it lays the list out from its end (`pinEnd`).
  //
  // The first that applies wins: the anchor a data change recorded; rows
  // [readMove] read above the first row shown (they keep it in place, as
  // rows measured there do); the first move of a reveal asked while this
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
  // there are measured.
  ({double correction, bool pinEnd}) _correctionBeforeBuild(
    double? readMove,
    MzExtentEasingState? easing,
  ) {
    var correction = correctionWithinRange(
      _anchor != null ? _anchor!.resolve() : resolveReestimateAnchor(),
    );
    if (readMove != null && anchorHeld == null && !_unseenIndex) {
      correction = correctionWithinRange(readMove);
    }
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
        anchorHeld == null;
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
  // above the scroll offset); for a pass laid out from the end ([pinEnd]),
  // the correction that keeps the list's end at the viewport's end; else
  // the sum of the moves of the rows measured above the view, the rows
  // filled in, a re-estimate and the pinned rows recovered.
  ({double pending, bool revealing}) _measureAndPlace(
    double scrollOffset, {
    required bool pinEnd,
    required MzExtentEasingState? easing,
    required bool offsetsRecomputed,
  }) {
    final endCorrection = !pinEnd
        ? null
        : easing != null
        ? () => easing.endCorrection(
            scrollOffset: constraints.scrollOffset,
            remaining: constraints.remainingPaintExtent,
            total: items.totalExtent,
          )
        : rangeEndShift;
    final totalBeforeMeasure = items.totalExtent;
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
    var offsetsChanged = respaced || _scratchPendingDeltas.isNotEmpty;
    if (offsetsChanged || pinEnd) {
      if (_scratchPendingDeltas.isNotEmpty) {
        pending += _applyHeightDeltas(_scratchPendingDeltas, scrollOffset);
      }
      if (heldCorrection(anchorHeld) case final held?) pending = held;
      final filled = _fillUncovered(
        pending,
        cacheStart,
        cacheEnd,
        keepFilling: revealing || pinEnd,
        endCorrection: endCorrection,
      );
      pending = filled.correction;
      if (filled.changed) offsetsChanged = true;
    }
    final heldAnchor = anchorHeld;
    anchorHeld = null;

    final reestimated =
        items.measuredCount != measuredItems && _estimatesDrifted;
    if (reestimated) {
      final moved = _reestimate(scrollOffset + pending);
      pending = heldCorrection(heldAnchor) ?? pending + moved;
    }
    if (endCorrection != null &&
        (items.totalExtent != totalBeforeMeasure ||
            (easing?.pinnedToReported ?? false))) {
      pending = endCorrection();
    }
    childManager.endLayout();

    _placeChildren(moved: offsetsChanged || reestimated || offsetsRecomputed);
    if (hasPinnedItems) {
      if (offsetsChanged || reestimated) computeActiveChains(scrollOffset);
      if (_recoverActivePins()) {
        computeActiveChains(scrollOffset);
        pending =
            heldCorrection(heldAnchor) ??
            endCorrection?.call() ??
            pending + _recoveredCorrection;
      }
    }
    return (pending: pending, revealing: revealing);
  }

  bool _hasTrailingSliver() {
    for (RenderObject? node = this; node != null; node = node.parent) {
      final parent = node.parent;
      if (parent is! RenderViewportBase) continue;
      final reverse = constraints.growthDirection == .reverse;
      RenderSliver? next(RenderSliver s) =>
          reverse ? parent.childBefore(s) : parent.childAfter(s);
      for (var s = next(node as RenderSliver); s != null; s = next(s)) {
        if (s.geometry == null || s.geometry!.scrollExtent > 0) return true;
      }
      return false;
    }
    return false;
  }

  // Scroll corrections asked for since the last pass that reported its
  // geometry, in debug builds.
  int _debugCorrections = 0;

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
    _scratchMissingActive.clear();
    items.keptRows.clear();
    pinnedHeaders.clear();
    pinnedFooters.clear();
  }

  // Phase 0: brings the item geometry up to date with the data, layout and
  // cross extent: a full layout, a cross-axis move only, or a patch of
  // the edited range. Returns whether the offsets the mounted children
  // sit at moved.
  bool _resolveFreshness() {
    if (_pinnedSample >= 0) {
      final sample = _pinnedSample;
      _pinnedSample = -1;
      if (sample < itemCount &&
          compiledIndex.flagsAt(sample) != 0 &&
          items.measuredHeaderCount == 0 &&
          items.measuredFooterCount == 0) {
        _measureSample(sample);
      }
    }
    if (!identical(_spaceIndex, compiledIndex) &&
        (_sectionSpacing != null || _space != null)) {
      _refreshSpace(inLayout: true);
    }
    final axisChanged = paintAxisDirection != _lastLayoutAxisDirection;
    final crossChanged =
        constraints.crossAxisExtent != _lastLayoutCrossAxisExtent ||
        constraints.crossAxisDirection != _lastLayoutCrossAxisDirection;
    if (axisChanged || crossChanged) clearReestimateAnchor();
    var recomputed = layoutDirty || axisChanged || crossChanged;
    var crossMoved = false;
    if (recomputed) {
      if (itemCount > 0) _bootstrapMeasure();
      final keepPlaces =
          !layoutDirty &&
          !axisChanged &&
          spliceStart < 0 &&
          items.length == itemCount;
      if (!_computeLayout(keepEstimate: true, keepPlaces: keepPlaces)) {
        recomputed = false;
        crossMoved = true;
      } else {
        layoutDirty = false;
        spliceStart = -1;
        maxHeaderExtentBound = -1;
        assert(++debugFullLayouts > 0, 'a debug count');
      }
      _lastLayoutCrossAxisExtent = constraints.crossAxisExtent;
      _lastLayoutCrossAxisDirection = constraints.crossAxisDirection;
      _lastLayoutAxisDirection = paintAxisDirection;
      if (onLayoutChanged != null) _notifyLayoutChanged = true;
    }
    final spliced = !recomputed && spliceStart >= 0;
    if (spliced) {
      final places = items.places;
      final patched = _space == null && places != null && places.isList;
      if (patched) {
        places.splice(
          compiledIndex,
          spliceStart,
          _spliceEnd,
          items.measuredItems(),
        );
      }
      spliceStart = -1;
      maxHeaderExtentBound = -1;
      items.invalidateRangeBounds();
      if (!patched) _computeLayout(keepEstimate: true);
    }
    return recomputed || spliced || crossMoved;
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
    recordLayoutPixels(viewportExtent);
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
    final lastCacheIdx = capZeroExtentEnd(
      firstCacheIdx,
      lastItemIntersecting(cacheEnd),
    );
    final index = compiledIndex;
    final anyPins = index.hasHeaders || index.hasFooters;
    final alive = _scratchAlive..clear();
    final aliveSorted = _scratchAliveSorted..clear();
    if (anyPins) {
      computeActiveChains(scrollOffset);
      for (var d = 0; d <= index.maxPinDepth; d++) {
        final h = activeHeaderByDepth[d];
        if (h >= 0) alive.add(h);
        final f = activeFooterByDepth[d];
        if (f >= 0) alive.add(f);
      }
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
    for (var i = firstCacheIdx; i <= lastCacheIdx; i++) {
      if (anyPins && index.flagsAt(i) != 0) continue;
      if (items.extentAt(i) == 0) {
        final next = items.skipZeroPlateau(i, lastCacheIdx);
        if (next > i) {
          i = next - 1;
          continue;
        }
      }
      if (!cm.isBuilt(i) || cm.isStale(i)) {
        _scratchBuilds.add(i);
      } else if (i == revealItem
          ? cm.isPlaceholder(i)
          : !cm.pacesVisible && itemVisible(i) && cm.isOffscreenDeferred(i)) {
        promotions.add(i);
      }
    }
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
    for (final child in mountedChildren) {
      final pd = pdOf(child);
      final i = pd.itemIndex;
      final drop = anyPins && index.flagsAt(i) != 0
          ? !alive.contains(i)
          : (i < firstCacheIdx || i > lastCacheIdx) &&
                !(_transition?.holds(child) ?? false);
      if (drop) pd.keepAlive ? _scratchKept.add(child) : _scratchDrops.add(i);
    }
    if (_scratchKept.isNotEmpty) {
      _scratchKept.forEach(_bucket);
      _scratchKept.clear();
      _detachParkedLayout();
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
      if (_parkedSinceLayout.isNotEmpty) _detachParkedLayout();
    }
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

  // Phase 3b: the cache range was chosen from estimates; when measurements
  // shrank the items, later ones now reach into it. Builds and measures
  // them until the range is covered, while no correction is [pending] (or
  // [keepFilling]), and returns [pending] with their corrections. Headers
  // and footers pulled into the range join too, as phase 1 would have
  // picked them at these offsets. A pass laid out from the end moves the
  // range by [endCorrection], the correction that pass makes.
  ({double correction, bool changed}) _fillUncovered(
    double pending,
    double cacheStart,
    double cacheEnd, {
    required bool keepFilling,
    required double Function()? endCorrection,
  }) {
    var correction = pending;
    var changed = false;
    var zeroFilled = 0;
    while (correction == 0 || keepFilling) {
      _scratchBuilds.clear();
      _scratchRest.clear();
      final endShift =
          endCorrection?.call() ?? (keepFilling ? revealRangeShift() : 0.0);
      final first = firstItemIntersecting(cacheStart + endShift);
      final last = capZeroExtentEnd(
        first,
        lastItemIntersecting(cacheEnd + endShift),
      );
      for (var i = first; i <= last; i++) {
        if (items.extentAt(i) == 0) {
          final next = items.skipZeroPlateau(i, last);
          if (next > i) {
            i = next - 1;
            continue;
          }
        }
        if (!childManager.isBuilt(i) || childManager.isStale(i)) {
          _scratchBuilds.add(i);
        } else if (itemChildren[i] case final c? when pdOf(c).keptAlive) {
          _leaveBucket(c);
          _scratchRest.add(i);
        }
      }
      if (_scratchBuilds.isEmpty && _scratchRest.isEmpty) break;
      changed = true;
      final moved = _buildAndMeasure(
        _scratchBuilds,
        extra: _scratchRest.isEmpty ? null : _scratchRest,
      );
      if (moved == null) break;
      correction += moved;
      if (_scratchBuilds.any((i) => items.extentAt(i) > 0)) {
        zeroFilled = 0;
      } else {
        zeroFilled += _scratchBuilds.length;
        // Unmount excess measured zero-extent rows while probing so long
        // zero runs do not accumulate hundreds of empty child RenderObjects.
        if (zeroFilled > 64) {
          _scratchDrops.clear();
          for (final i in _scratchBuilds) {
            if (compiledIndex.flagsAt(i) != 0) continue;
            final c = itemChildren[i];
            if (c != null && !pdOf(c).keepAlive) _scratchDrops.add(i);
          }
          if (_scratchDrops.isNotEmpty) {
            _inBuild(() => childManager.batchUpdate(drops: _scratchDrops));
          }
        }
        if (zeroFilled >= _kMaxZeroExtentProbe) break;
      }
    }
    return (correction: correction, changed: changed);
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

  // The correction [_recoverActivePins] measured.
  double _recoveredCorrection = 0;

  // Phase 4: builds and lays out the active pinned items measurements made
  // active after phase 1. Returns whether their measurements moved the
  // items, by [_recoveredCorrection].
  bool _recoverActivePins() {
    _scratchRest.clear();
    void check(int i) {
      if (i < 0) return;
      final c = itemChildren[i];
      if (c == null) {
        _scratchMissingActive.add(i);
      } else if (pdOf(c).keptAlive) {
        _leaveBucket(c);
        _scratchRest.add(i);
      }
    }

    for (var d = 0; d <= compiledIndex.maxPinDepth; d++) {
      check(activeHeaderByDepth[d]);
      check(activeFooterByDepth[d]);
    }
    if (_scratchMissingActive.isEmpty && _scratchRest.isEmpty) return false;
    final moved = _buildAndMeasure(
      _scratchMissingActive,
      extra: _scratchRest.isEmpty ? null : _scratchRest,
    );
    if (moved == null) return false;
    _recoveredCorrection = moved;
    _placeMounted(keepPinned: true);
    return true;
  }

  // Phase 6: reports this pass's geometry.
  void _reportGeometry(double paintExtent) {
    final total = items.totalExtent;
    lastReportedExtent = total;
    lastPrecedingExtent = constraints.precedingScrollExtent;
    correctedSinceReport = false;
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

  /// Items the reads of unread items ([readItems]) so far walked: the items
  /// they read, not the span from a section head far above them.
  @visibleForTesting
  int debugItemsReadWalked = 0;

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
    if (pd is! MzSliverParentData || child is! RenderBox) return false;
    // As paint: parked and not-yet-laid-out children, the hidden drag
    // source and zero-opacity ghosts are skipped.
    if (pd.itemIndex < 0 ||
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
