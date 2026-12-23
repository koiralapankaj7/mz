/// @docImport 'package:flutter/rendering.dart';
/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_slivers/src/render/render_mz_sliver.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/layout/item_places.dart';
import 'package:mz_slivers/src/layout/mz_sliver_layout.dart';

/// Per-item geometry storage written by an [MzSliverLayout] and owned by the
/// sliver render object across layout passes.
///
/// A layout either writes every item's position into the typed arrays
/// ([naturalOffsets], [extents], [crossOffsets], [crossExtents]) after calling
/// [ensureSized], or installs lazy computed placements (as [MzListLayout] and
/// regular [MzGridLayout] do, analogous to [SliverGridLayout]).
///
/// The renderer supplies its internal sink automatically; the
/// [MzItemLayoutSink.new] factory constructs a standalone sink for driving a
/// layout directly in unit tests.
///
/// See also:
///
/// * [MzSliverLayout.computeLayout], which populates this sink.
/// * [MzItemExtentSource], which supplies item extents and kinds to layouts.
abstract final class MzItemLayoutSink {
  /// Creates an empty [MzItemLayoutSink] with zero items.
  factory MzItemLayoutSink() = MzItemExtents;

  /// The per-item main-axis offsets from the sliver's leading edge, in scroll
  /// offset coordinates.
  ///
  /// Reading this getter on a lazy computed layout (such as [MzListLayout] or
  /// [MzGridLayout]) settles pending shifts and materializes lazy placement
  /// into `O(N)` dense [Float64List] arrays; accessing it on large datasets is
  /// only intended for layouts that write dense arrays.
  Float64List get naturalOffsets;

  /// The per-item main-axis extents returned by [MzItemExtentSource.extentOf]
  /// or imposed by the layout (such as grid cells).
  ///
  /// Reading this getter on a lazy computed layout materializes lazy placement
  /// into `O(N)` dense [Float64List] arrays.
  Float64List get extents;

  /// The per-item cross-axis offsets from the leading cross-axis edge (`0.0`
  /// for full-width items, or the column offset for grid and masonry cells).
  ///
  /// Reading this getter on a lazy computed layout materializes lazy placement
  /// into `O(N)` dense [Float64List] arrays.
  Float64List get crossOffsets;

  /// The per-item cross-axis extents (`constraints.crossAxisExtent` for
  /// full-width items, or cell width for grid and masonry items).
  ///
  /// Reading this getter on a lazy computed layout materializes lazy placement
  /// into `O(N)` dense [Float64List] arrays.
  Float64List get crossExtents;

  /// The total scroll extent across all items, spacing, and padding.
  ///
  /// Populated by the renderer from the return value of
  /// [MzSliverLayout.computeLayout] and updated by
  /// [MzSliverLayout.applyExtentChanges].
  double get totalExtent;
  set totalExtent(double value);

  /// Resizes all backing typed arrays to hold at least [itemCount] entries.
  ///
  /// Safe to call repeatedly when already sized appropriately, in which case
  /// this method is a no-op.
  void ensureSized(int itemCount);
}

/// A layout's placement of the items an [MzItemLayoutSink] holds from
/// [MzItemExtents.placedBefore] on, left for when they are read.
@internal
// A class, not a function: a layout finds its own placement again.
// ignore: one_member_abstracts
abstract class MzDeferredPlacement {
  /// Places items `[from, to)`, after the items before [from], which hold
  /// this placement's result, and sets the store's total extent: exact
  /// once [to] is the item count, an estimate before.
  void place(int from, int to);
}

/// The per-item geometry of a [RenderMzSliver]: offsets (with a lazy pending
/// move), main and cross extents, the measured extents with their running sums
/// by kind, and the visible-range searches over them.
///
/// It keeps no row identity: like [RenderSliverMultiBoxAdaptor], the list knows
/// a row's key only from its mounted element.
///
/// Single items are read through [offsetAt], [extentAt], [crossOffsetOf],
/// [crossExtentOf] and [measuredAt]; the whole arrays are [naturalOffsets],
/// [extents], [crossOffsets], [crossExtents] and [offsetStore], which
/// computed [places] write out first. A data change lays the items out
/// again from the index (decision D1): the arrays keep no edit history.
///
/// Pure typed-array logic. A `final class` with one implementation, held
/// once per renderer, so its members stay monomorphic and inline.
@internal
final class MzItemExtents implements MzItemLayoutSink {
  /// The current index, whose pin flags ([MzSliverIndex.flagsAt]: bit 0 header,
  /// bit 1 footer, zero for an item) tell the kinds apart.
  ///
  /// Set by the renderer when it adopts an index.
  MzSliverIndex? index;

  /// Space laid out before each item by `MzSliver.sectionSpacing`, length item
  /// count + 1; null when no decoration asks for any.
  ///
  /// Set by the renderer as it resolves the spacing.
  MzSectionSpace? spaceForLayout;

  /// The rows the previous layout laid out that this one keeps, in item
  /// order: the renderer holds the first in place, as [RenderSliverList]
  /// keeps its children, and [MzMasonryLayout] places the tiles above the
  /// kept ones of their column above them.
  final Set<int> keptRows = <int>{};

  // The pin flags of item [i], 0 outside the index.
  int _flagsAt(int i) =>
      index != null && i >= 0 && i < index!.itemCount ? index!.flagsAt(i) : 0;

  // ---- Geometry storage -------------------------------------------------

  // Offsets, extents and (unless [uniformCrossAxis]) cross-axis offsets
  // and extents, one entry per item. The cross-axis arrays are empty when
  // the items share one cross-axis placement.
  Float64List _offsets = _noItems;
  Float64List _extents = _noItems;
  Float64List _crossOffsetBuffer = _noItems;
  Float64List _crossExtentBuffer = _noItems;
  int _length = 0;

  // ---- Offsets ----------------------------------------------------------

  /// Item offsets as stored, except from [shiftFrom] on: either those items lie
  /// [shift] further along (measurements or an edit before them moved them, and
  /// the move waits until something reads every offset, [naturalOffsets]), or,
  /// with a [deferred] placement, the layout has not placed them yet and places
  /// them as they are read.
  ///
  /// Single items read through [offsetAt].
  Float64List get offsetStore => _offsets;

  /// Raw backing extent buffer (may exceed [_length] or lag behind [deferred]).
  Float64List get extentStore => _extents;

  /// Raw backing cross-axis offset buffer.
  Float64List get crossOffsetStore => _crossOffsetBuffer;

  /// Raw backing cross-axis extent buffer.
  Float64List get crossExtentStore => _crossExtentBuffer;

  /// The first item of the pending move or placement, or [noShift] for
  /// none.
  int shiftFrom = noShift;
  double shift = 0;

  /// The placement of the items from [shiftFrom] on that a layout left for
  /// when they are read ([MzMasonryLayout] while rows measure), or null.
  MzDeferredPlacement? deferred;

  /// Sentinel for "no pending shift or deferred placement" (fits 30-bit SMI).
  static const int noShift = 0x3fffffff;

  // Estimate slot indices for [estimates] and bucket indices for [_sums]/[_counts].
  static const int _kEstItem = 0;
  static const int _kEstHeader = 1;
  static const int _kEstFooter = 2;
  static const int _kEstLooseHeader = 3;
  static const int _kEstimateSlots = 4;
  static const int _kMeasureBins = 3;

  // Marker stored in [_measured] when a previously listed item was forgotten.
  static const double _kForgotten = 1;

  /// The number of items the arrays describe.
  int get length => _length;

  /// Every item offset, with the pending move applied first.
  @override
  Float64List get naturalOffsets {
    if (shiftFrom < _length) _settleShift();
    return _viewOf(_offsets);
  }

  Float64List _viewOf(Float64List buffer) =>
      buffer.length <= _length
      ? buffer
      : Float64List.sublistView(buffer, 0, _length);

  /// Forgets the pending move or placement: every offset is about to be written
  /// anew.
  ///
  /// With [keepPlaces] (only the constraints changed since the last layout,
  /// over the same items and extents), computed [places] keep their pieces for
  /// the next layout to give new tiles.
  void dropShift({bool keepPlaces = false, bool clearSlack = true}) {
    if (keepPlaces && _places != null) return;
    shiftFrom = noShift;
    shift = 0;
    deferred = null;
    if (clearSlack) _offsetSlack = 0;
    _places?.clear();
    _places = null;
  }

  /// The offset of item [index], pending move or placement included.
  double offsetAt(int index) =>
      index < shiftFrom ? _offsets[index] : _offsetAfterShift(index);

  double _offsetAfterShift(int index) {
    final places = _places;
    if (places != null) return places.offsetOf(index);
    if (deferred == null) return _offsets[index] + shift;
    placeThrough(index);
    return _offsets[index];
  }

  int get placedBefore => deferred == null ? _length : shiftFrom;

  void defer(MzDeferredPlacement? placement, int from) {
    assert(
      deferred != null || shiftFrom >= _length,
      'a placement is deferred over a pending move',
    );
    if (placement == null || from >= _length) {
      dropShift(clearSlack: false);
      return;
    }
    deferred = placement;
    shiftFrom = from;
    _deferredFrom = from;
    shift = 0;
  }

  // Where the deferred placement last started ([defer]). Each call of
  // [placeThrough] places at least as many items as the placement has
  // placed since, as a growable list doubles its capacity: reading the
  // items one by one places each once, in a number of calls logarithmic
  // in their count, and places at most twice the items read.
  int _deferredFrom = 0;

  void placeThrough(int index) {
    final placement = deferred;
    if (placement == null || index < shiftFrom) return;
    final from = shiftFrom;
    final n = _length;
    final grow = math.max(1, from - _deferredFrom);
    final to = math.min(n, math.max(index + 1, from + grow));
    ensureCapacity(to, preserve: from);
    placement.place(from, to);
    noteMoved(to - from);
    if (to >= n) {
      dropShift(clearSlack: false);
    } else {
      shiftFrom = to;
    }
  }

  int placedPast(double offset) {
    while (deferred != null &&
        (shiftFrom == 0 || _offsets[shiftFrom - 1] <= offset)) {
      placeThrough(shiftFrom);
    }
    return placedBefore;
  }

  void noteMoved(int count) {
    assert((debugOffsetsShifted += count) >= 0, 'a debug count');
  }

  // Applies the pending move, or places the deferred items.
  void _settleShift() {
    if (_places != null) {
      _writePlaces();
    } else if (deferred != null) {
      placeThrough(_length - 1);
    } else {
      _addTo(shiftFrom, _length, shift);
      dropShift(clearSlack: false);
    }
  }

  // Adds [delta] to the stored offsets of items `[from, to)`.
  void _addTo(int from, int to, double delta) {
    if (from >= to || delta == 0) return;
    final store = _offsets;
    for (var i = from; i < to; i++) {
      store[i] += delta;
    }
    noteMoved(to - from);
  }

  /// Every item's extent, written out first when [places] compute them.
  @override
  Float64List get extents {
    if (_places != null) _writePlaces();
    return _viewOf(_extents);
  }

  @override
  Float64List get crossOffsets {
    if (_places != null) _writePlaces();
    return _hasCross ? _viewOf(_crossOffsetBuffer) : _noItems;
  }

  @override
  Float64List get crossExtents {
    if (_places != null) _writePlaces();
    return _hasCross ? _viewOf(_crossExtentBuffer) : _noItems;
  }

  // Whether the items keep per-item cross-axis placement ([crossOffsets]
  // and [crossExtents] hold every item).
  bool _hasCross = false;

  /// The extent of item [index].
  double extentAt(int index) {
    if (_places case final p?) return p.extentAt(index);
    if (deferred != null && index >= shiftFrom) placeThrough(index);
    return _extents[index];
  }

  // ---- Computed places ----------------------------------------------------

  MzItemPlaces? _places;
  MzItemPlaces? _spare;

  /// The places that compute the items' places, or null when the arrays hold
  /// them.
  ///
  /// While set, every offset read takes the slow path of [offsetAt]
  /// ([shiftFrom] is 0), and the arrays are stale.
  MzItemPlaces? get places => _places;

  void _dropBounds() {
    _maxBottomUpTo = _noItems;
    _boundsValidBefore = 0;
  }

  MzItemPlaces placesFor(int itemCount) {
    deferred = null;
    if (_offsets.isNotEmpty) {
      _offsets = _extents = _noItems;
      _dropCross();
    }
    if (_maxBottomUpTo.isNotEmpty) _dropBounds();
    _length = itemCount;
    shiftFrom = 0;
    shift = 0;
    return _places = _spare ??= MzItemPlaces(this);
  }

  // Writes every item's place from the [places] into the arrays, which
  // then hold them, and drops the places.
  void _writePlaces() {
    final places = _places!;
    shiftFrom = noShift;
    if (_offsets.length != _length) {
      _offsets = Float64List(_length);
      _extents = Float64List(_length);
      _dropCross();
      assert((debugItemArraysAllocated += 2) >= 0, 'a debug count');
    }
    if (!uniformCrossAxis && !_hasCross) _allocateCross();
    _totalExtent = places.totalExtent;
    _places = null;
    places
      ..writeAll(_offsets, _extents, crossOffsets, crossExtents)
      ..clear();
    noteMoved(_length);
  }

  // Gives the cross-axis buffers the shape of the geometry buffers,
  // zeroed.
  void _allocateCross() {
    _crossOffsetBuffer = Float64List(_offsets.length);
    _crossExtentBuffer = Float64List(_offsets.length);
    _hasCross = true;
    assert((debugItemArraysAllocated += 2) >= 0, 'a debug count');
  }

  /// The total extent: the [places]' while they compute the items' places
  /// (it follows the estimates), else as last set.
  @override
  double get totalExtent => _places?.totalExtent ?? _totalExtent;
  @override
  set totalExtent(double value) => _totalExtent = value;
  double _totalExtent = 0;

  // ---- Uniform cross axis -------------------------------------------------
  //
  // A layout whose items share one cross-axis placement (lists) keeps it as
  // four scalars, one pair for items and one for pinned items, instead of
  // two per-item arrays (16 bytes per item).

  /// Whether the scalars below hold the cross-axis placement and the
  /// per-item arrays are empty.
  bool uniformCrossAxis = false;
  double itemCrossOffset = 0;
  double itemCrossExtent = 0;
  double pinnedCrossOffset = 0;
  double pinnedCrossExtent = 0;

  // The per-item array of a list without items, or without per-item
  // cross-axis values.
  static final Float64List _noItems = Float64List(0);

  double _crossOf(int i, {required bool extent}) {
    if (uniformCrossAxis) {
      return _flagsAt(i) != 0
          ? (extent ? pinnedCrossExtent : pinnedCrossOffset)
          : (extent ? itemCrossExtent : itemCrossOffset);
    }
    if (i < 0 || i >= _length) return 0;
    if (i >= shiftFrom) {
      if (_places case final p?) {
        return extent ? p.crossExtentOf(i) : p.crossOffsetOf(i);
      }
      if (deferred != null) placeThrough(i);
    }
    return _hasCross
        ? (extent ? _crossExtentBuffer[i] : _crossOffsetBuffer[i])
        : 0.0;
  }

  /// Cross-axis offset of item [i].
  double crossOffsetOf(int i) => _crossOf(i, extent: false);

  /// Cross-axis extent of item [i].
  double crossExtentOf(int i) => _crossOf(i, extent: true);

  void _dropCross() {
    _hasCross = false;
    _crossOffsetBuffer = _crossExtentBuffer = _noItems;
  }

  /// After a full layout of a layout whose items share a cross-axis placement
  /// ([uniform]), samples the per-item arrays once for an item and once for a
  /// pinned item of the first [count] items, keeps the values as scalars and
  /// frees the arrays.
  ///
  /// O(items up to the first of each kind).
  void collapseUniformCrossAxis({required bool uniform, required int count}) {
    if (!uniform) {
      uniformCrossAxis = false;
      return;
    }
    if (_places?.listCrossAxis case (final offset, final extent, final full)?) {
      // A list's items at one place, its headers and footers across.
      itemCrossOffset = offset;
      itemCrossExtent = extent;
      pinnedCrossOffset = 0;
      pinnedCrossExtent = full;
    } else {
      var item = -1;
      var pinned = -1;
      for (var i = 0; i < count && (item < 0 || pinned < 0); i++) {
        if (_flagsAt(i) == 0) {
          if (item < 0) item = i;
        } else if (pinned < 0) {
          pinned = i;
        }
      }
      itemCrossOffset = item >= 0 ? crossOffsetOf(item) : 0;
      itemCrossExtent = item >= 0 ? crossExtentOf(item) : 0;
      pinnedCrossOffset = pinned >= 0 ? crossOffsetOf(pinned) : 0;
      pinnedCrossExtent = pinned >= 0 ? crossExtentOf(pinned) : 0;
    }
    uniformCrossAxis = true;
    // [ensureSized] allocates them again for a layout that writes them.
    _dropCross();
  }

  @override
  void ensureSized(int itemCount) {
    final len = _offsets.length;
    final grow = len < itemCount;
    final shrink = len > 256 && itemCount * 4 < len;
    if (_length != itemCount || grow || shrink) {
      dropShift();
      if (grow || shrink) {
        final cap = itemCount == 0
            ? 0
            : (grow ? math.max(itemCount, len * 2) : math.max(itemCount, 256));
        _offsets = cap == 0 ? _noItems : Float64List(cap);
        _extents = cap == 0 ? _noItems : Float64List(cap);
        _dropCross();
        assert((debugItemArraysAllocated += 2) >= 0, 'a debug count');
      }
      _dropBounds();
      _length = itemCount;
    }
    // Checked on their own: a uniform cross axis freed them.
    if (!_hasCross) _allocateCross();
  }

  /// Sizes logical length to [itemCount] while allocating backing buffers for
  /// only [initialCapacity] items up front, preserving `[0, preserve)` entries.
  void ensureDeferred(
    int itemCount,
    int initialCapacity, {
    int preserve = 0,
  }) {
    final needed = math.min(itemCount, math.max(initialCapacity, preserve));
    if (_places != null) {
      _places!.clear();
      _places = null;
    }
    _length = itemCount;
    _boundsValidBefore = math.min(_boundsValidBefore, preserve);
    ensureCapacity(needed, preserve: preserve);
    if (!_hasCross) _allocateCross();
  }

  /// Ensures backing buffers hold at least [needed] items, copying
  /// `[0, preserve)` when reallocating.
  void ensureCapacity(int needed, {int preserve = 0}) {
    if (needed <= _offsets.length) return;
    final cap = math.min(_length, math.max(needed, _offsets.length * 2));
    final keep = math.min(preserve, _offsets.length);
    final nextOffsets = Float64List(cap);
    final nextExtents = Float64List(cap);
    if (keep > 0) {
      nextOffsets.setRange(0, keep, _offsets);
      nextExtents.setRange(0, keep, _extents);
    }
    _offsets = nextOffsets;
    _extents = nextExtents;
    assert((debugItemArraysAllocated += 2) >= 0, 'a debug count');
    if (_hasCross) {
      final nextCrossOff = Float64List(cap);
      final nextCrossExt = Float64List(cap);
      if (keep > 0) {
        nextCrossOff.setRange(0, keep, _crossOffsetBuffer);
        nextCrossExt.setRange(0, keep, _crossExtentBuffer);
      }
      _crossOffsetBuffer = nextCrossOff;
      _crossExtentBuffer = nextCrossExt;
      assert((debugItemArraysAllocated += 2) >= 0, 'a debug count');
    }
  }

  /// Frees every array and releases cached references.
  void clear() {
    dropShift();
    _offsets = _extents = _noItems;
    _dropBounds();
    resetRows(0);
    _dropCross();
    clearSums();
    keptRows.clear();
    _spare?.clear();
    _spare = null;
    index = null;
    spaceForLayout = null;
    _length = 0;
  }

  /// [MzSliverLayout.applyExtentChanges]'s forward sweep: sets the new
  /// [changes] and moves every item after a change by the changes before
  /// it.
  ///
  /// Only the items from the first change to the last one move here: the
  /// items after them move together, so their move and the pending one
  /// ([shift]) become one pending move ([mergeMove]). The work follows the
  /// changes and their distance to the pending move, not the item count:
  /// scrolling into rows not measured yet, either way, measures rows next
  /// to the ones measured the frame before.
  void applyExtentChangesLazily(Map<int, double> changes) {
    if (_places case final places?) {
      if (places.applyChanges(changes)) return;
      _writePlaces();
    }
    final changed = _scratchChanged
      ..clear()
      ..addAll(changes.keys)
      ..sort();
    final end = changed.last + 1;
    var cumulative = 0.0;
    var next = 0;
    for (var i = changed.first; i < end; i++) {
      _offsets[i] += cumulative;
      if (changed[next] == i) {
        final delta = changes[i]! - _extents[i];
        _extents[i] += delta;
        cumulative += delta;
        next++;
      }
    }
    noteMoved(end - changed.first);
    totalExtent += cumulative;
    final (sf, sh) = mergeMove(
      _length,
      (shiftFrom, shift),
      end,
      cumulative,
      _addTo,
    );
    shiftFrom = sf;
    shift = sh;
  }

  // Scratch list of [applyExtentChangesLazily]: the changed items.
  final List<int> _scratchChanged = <int>[];

  // ---- Visible-range search -----------------------------------------------

  // Running maximum of item ends for layouts whose ends are not monotonic
  // (see `MzSliverLayout.offsetsMonotonic`): `_maxBottomUpTo[i]` is the
  // furthest end of items `0..i`. Monotonic, so the visible range is still
  // found by binary search. Offsets never decrease in any layout, so they
  // need no such bound.
  //
  // Valid before [_boundsValidBefore], and extended on demand only as far
  // as a search needs: a measurement moves the items from its row on, and
  // the next search recomputes the bounds from there to the viewport, not
  // to the end of the list.
  Float64List _maxBottomUpTo = Float64List(0);
  int _boundsValidBefore = 0;

  // Upper bound on cross-column offset inversions `offsetAt(a) - offsetAt(b)`
  // for `a < b` (zero for every monotonic layout; increased when masonry
  // absorbs a measurement above kept rows in a single column).
  double _offsetSlack = 0;

  /// Records that a single-column adjustment moved offsets by up to [delta].
  void noteOffsetSlack(double delta) {
    if (delta > 0) _offsetSlack += delta;
  }

  /// Marks the running bounds from item [from] on stale: the offsets or
  /// extents there moved.
  void invalidateRangeBounds([int from = 0]) {
    if (from < _boundsValidBefore) _boundsValidBefore = from;
  }

  // Extends the running bounds through item [index].
  void _boundsThrough(int index) {
    if (_maxBottomUpTo.length <= index) {
      final cap = math.min(
        _length,
        math.max(index + 1, math.max(64, _maxBottomUpTo.length * 2)),
      );
      final next = Float64List(cap);
      if (_boundsValidBefore > 0) {
        next.setRange(
          0,
          math.min(_boundsValidBefore, _maxBottomUpTo.length),
          _maxBottomUpTo,
        );
      }
      _maxBottomUpTo = next;
    }
    var i = _boundsValidBefore;
    if (i > index) return;
    var maxBottom = i == 0 ? double.negativeInfinity : _maxBottomUpTo[i - 1];
    for (; i <= index; i++) {
      maxBottom = math.max(maxBottom, offsetAt(i) + extentAt(i));
      _maxBottomUpTo[i] = maxBottom;
    }
    _boundsValidBefore = index + 1;
  }

  // The number of items, from the first, a search for [target] may look
  // at: all of them, or with a [deferred] placement the items placed so
  // far once one of them starts past [target] (offsets never decrease, so
  // no later item starts before it).
  int _searchable(double target) =>
      deferred == null ? _length : placedPast(target);

  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  int _bsearch(int hi, bool Function(int mid) less) {
    var lo = 0;
    var end = hi;
    while (lo < end) {
      final mid = (lo + end) >>> 1;
      less(mid) ? lo = mid + 1 : end = mid;
    }
    return lo;
  }

  /// Skips over a plateau of at least [_kMaxZeroExtentWindow] consecutive
  /// zero-extent items starting at [index] (up through [limit]) in O(log N),
  /// returning the first positive-extent item at or after the plateau (or
  /// `limit + 1` when every remaining item through [limit] has zero extent).
  int skipZeroPlateau(int index, int limit) {
    final probe = index + _kMaxZeroExtentWindow - 1;
    if (_offsetSlack > 0 ||
        probe > limit ||
        extentAt(index) != 0 ||
        extentAt(probe) != 0 ||
        offsetAt(probe) != offsetAt(index)) {
      return index;
    }
    final at = offsetAt(index);
    final pHi = _bsearch(limit + 1, (m) => offsetAt(m) <= at);
    if (pHi > index && pHi - 1 <= limit && extentAt(pHi - 1) > 0) {
      return pHi - 1;
    }
    return pHi;
  }

  /// Smallest index of the first [count] items whose item ends past [target]
  /// (an item ending exactly at it is left out, as in [SliverFixedExtentList]),
  /// or the last item when none does.
  ///
  /// A [target] at or before the start gives item 0. Binary search; [monotonic]
  /// says item ends never decrease.
  int firstIntersecting(double target, int count, {required bool monotonic}) {
    if (count == 0) return 0;
    if (target <= 0) {
      if (totalExtent > 0 && extentAt(0) == 0 && offsetAt(0) == 0) {
        final next = skipZeroPlateau(0, count - 1);
        if (next < count) return next;
      }
      return 0;
    }
    if (!monotonic) {
      final bound = target + _offsetSlack;
      final n = _searchable(target);
      final last = math.min(n - 1, _bsearch(n, (m) => offsetAt(m) <= bound));
      if (last < 0) return 0;
      _boundsThrough(last);
      return _bsearch(
        last + 1,
        (m) => _maxBottomUpTo[m] <= target,
      ).clamp(0, count - 1);
    }
    return _bsearch(
      _length,
      (m) => offsetAt(m) + extentAt(m) <= target,
    ).clamp(0, count - 1);
  }

  // Maximum consecutive 0-extent items allowed in a single visible range
  // query so 0-extent lists or 0-width grids never mount all N items at once.
  static const int _kMaxZeroExtentWindow = 64;

  /// Largest index of the first [count] items whose item top is `< target`.
  int lastIntersecting(double target, int count) {
    if (count == 0) return -1;
    if (_places case final p? when p.isEmptyCrossGrid && !p.hasSpanningPieces) {
      return -1;
    }
    final bound = target + _offsetSlack;
    var last = _bsearch(_searchable(target), (m) => offsetAt(m) < bound) - 1;
    while (_offsetSlack > 0 && last >= 0 && offsetAt(last) >= target) {
      last--;
    }
    if (last >= _kMaxZeroExtentWindow &&
        offsetAt(last) == offsetAt(last - _kMaxZeroExtentWindow) &&
        extentAt(last) == 0 &&
        extentAt(last - 1) == 0 &&
        extentAt(last - _kMaxZeroExtentWindow) == 0) {
      final atLast = offsetAt(last);
      final pLo = _bsearch(last, (mid) => offsetAt(mid) < atLast);
      last = math.min(last, pLo + _kMaxZeroExtentWindow - 1);
    }
    return last.clamp(-1, count - 1);
  }

  // ---- Measured extents -------------------------------------------------
  //
  // Sums and counts stay split by kind so that an estimate can prefer its
  // own kind (item, header or footer): footers are usually shorter than
  // headers, and a mixed pinned average would skew every unmeasured
  // header's estimate.

  // The measured extent of every item, negated (`-0.0` for a measured
  // 0), for at least [rowLength] items; a non-negative entry (a new
  // array's 0) is not measured, so a new array needs no fill. A positive
  // entry is not measured but still in [_measuredItems] ([_forget]).
  Float64List _measured = _noItems;
  int _rowLength = 0;

  // The items [_measured] holds an extent for (and those it forgot since
  // [resetRows]), each once, so that [resetRows] clears them alone.
  final List<int> _measuredItems = <int>[];
  bool _measuredSorted = true;

  /// The number of items the measured extents describe.
  int get rowLength => _rowLength;

  /// The measured extent of item [index], NaN when not measured.
  double measuredAt(int index) =>
      _measured[index].isNegative ? -_measured[index] : double.nan;

  /// Returns whether item [i] lays out at an estimate: neither measured nor
  /// declared.
  bool estimatedAt(int i) =>
      (i >= _measured.length || !_measured[i].isNegative) &&
      (index?.declaredAt(i).isNaN ?? true);

  /// The extent of an item, a header and a footer that pin, and a header
  /// that scrolls, neither measured nor declared ([estimateKindAt]), as
  /// the renderer sets them: [places] read them as they place, so a new
  /// estimate lays nothing out again.
  final Float64List estimates = Float64List(_kEstimateSlots);

  /// Which of [estimates] item [i] takes when estimated.
  int estimateKindAt(int i) {
    final idx = index;
    if (idx == null) return _kEstItem;
    final flags = idx.flagsAt(i);
    if (flags != 0) {
      return flags & mzPinHeaderFlag != 0 ? _kEstHeader : _kEstFooter;
    }
    return idx.isBoundary(i) ? _kEstLooseHeader : _kEstItem;
  }

  /// Sets the measured extent of item [index] to [value] without counting
  /// it in the averages: an edit moved it there.
  void moveMeasured(int index, double value) {
    _list(index);
    _measured[index] = -value;
  }

  // Lists item [index] in [_measuredItems] unless it is.
  void _list(int index) {
    final s = _measured[index];
    if (s != 0 || s.isNegative) return;
    if (_measuredItems.isNotEmpty && index < _measuredItems.last) {
      _measuredSorted = false;
    }
    _measuredItems.add(index);
  }

  // Clears the measured extent of item [index] (it stays listed),
  // taking it out of the averages of [flags]'s kind.
  void _forget(int index, int flags) {
    final stored = _measured[index];
    if (!stored.isNegative) return;
    unbin(flags, -stored);
    _measured[index] = _kForgotten;
  }

  void _resizeMeasured(int n, {required bool copy}) {
    final len = _measured.length;
    final nextLen = len < n
        ? math.max(n, len * 2)
        : (len > 256 && n * 4 < len ? (n == 0 ? 0 : math.max(n, 256)) : -1);
    if (nextLen >= 0) {
      final old = _measured;
      _measured = nextLen == 0 ? _noItems : Float64List(nextLen);
      if (copy && n > 0) _measured.setRange(0, math.min(n, len), old);
    }
    _rowLength = n;
  }

  /// Keeps the measured extent of every item at its index for the [n] items of
  /// the new [index] (those past the old count unmeasured), counted by the
  /// kinds [index] gives them; [old] is the index they were measured under.
  ///
  /// A pinned item [index] has not read, or whose declared extent changed,
  /// loses its measurement. Returns whether a declared extent changed.
  ///
  /// Costs the measured items and the pinned items of both indexes, not
  /// the item count: a plain item stays one unless [index] read it as a
  /// pinned one.
  bool keepRows(int n, MzSliverIndex old) {
    final index = this.index!;
    if (n < _rowLength) {
      _measuredItems.removeWhere((i) {
        if (i < n) return false;
        _forget(i, i < old.itemCount ? old.flagsAt(i) : 0);
        _measured[i] = 0;
        return true;
      });
    }
    _resizeMeasured(n, copy: true);
    var changed = false;
    // A pinned item of either index is counted by its kind now. One not
    // read yet would count as a plain item, and a header's or a footer's
    // extent is no plain item's estimate. Two-pointer merge over sorted lists
    // avoids allocating a Set.
    final a = old.pinnedIndicesSorted;
    final b = index.pinnedIndicesSorted;
    for (var ia = 0, ib = 0; ia < a.length || ib < b.length;) {
      final i = ib >= b.length || (ia < a.length && a[ia] <= b[ib])
          ? a[ia++]
          : b[ib++];
      if (ib < b.length && b[ib] == i) ib++;
      final value = i < n && i < old.itemCount ? measuredAt(i) : double.nan;
      if (value.isNaN) continue;
      final was = old.flagsAt(i);
      if (was != 0 && !index.isRead(i)) {
        _forget(i, was);
        continue;
      }
      final flags = index.flagsAt(i);
      final declared = index.declaredAt(i);
      if (flags != 0 && !declared.isNaN && declared != old.declaredAt(i)) {
        _forget(i, was);
        changed = true;
      } else if (flags != was) {
        unbin(was, value);
        bin(flags, value);
      }
    }
    return changed;
  }

  /// The measured items that do not pin (items and section starts), in
  /// item order: O(measured items).
  List<int> measuredItems() {
    if (_measuredItems.isEmpty) return const <int>[];
    if (!_measuredSorted) {
      _measuredItems.sort();
      _measuredSorted = true;
    }
    return [
      for (final i in _measuredItems)
        if (_measured[i].isNegative && _flagsAt(i) == 0) i,
    ];
  }

  /// Starts the measured extents over for [n] items: none measured.
  ///
  /// Costs the items measured, as the array is kept while it holds [n] (and
  /// shrunk on large reductions).
  void resetRows(int n) {
    for (final i in _measuredItems) {
      _measured[i] = 0;
    }
    _measuredItems.clear();
    _measuredSorted = true;
    _resizeMeasured(n, copy: false);
  }

  final Float64List _sums = Float64List(_kMeasureBins);
  final Int32List _counts = Int32List(_kMeasureBins);

  // The bucket of an item with [flags]: item, pinned header, or pinned footer.
  static int _kind(int flags) => flags == 0
      ? _kEstItem
      : (flags & mzPinHeaderFlag != 0 ? _kEstHeader : _kEstFooter);

  int get measuredItemCount => _counts[_kEstItem];
  int get measuredCount =>
      _counts[_kEstItem] + _counts[_kEstHeader] + _counts[_kEstFooter];
  int get measuredHeaderCount => _counts[_kEstHeader];
  int get measuredFooterCount => _counts[_kEstFooter];

  double? _average(int kind) =>
      _counts[kind] > 0 ? _sums[kind] / _counts[kind] : null;

  double? get averageMeasuredItem => _average(_kEstItem);
  double? get averageMeasuredHeader => _average(_kEstHeader);
  double? get averageMeasuredFooter => _average(_kEstFooter);

  /// Average measured extent of any pinned item.
  double? get averageMeasuredAnyPinned {
    final count = _counts[_kEstHeader] + _counts[_kEstFooter];
    return count > 0 ? (_sums[_kEstHeader] + _sums[_kEstFooter]) / count : null;
  }

  /// Records [value] as the measured extent of item [index], under its
  /// kind.
  void record(int index, double value) {
    final old = measuredAt(index);
    _list(index);
    _measured[index] = -value;
    final flags = _flagsAt(index);
    old.isNaN ? bin(flags, value) : _sums[_kind(flags)] += value - old;
  }

  void _addBin(int flags, double value, int delta) {
    final kind = _kind(flags);
    _sums[kind] += value;
    _counts[kind] += delta;
  }

  /// Adds a measured [value] to the sums of the kind [flags] says.
  void bin(int flags, double value) => _addBin(flags, value, 1);

  /// Removes a measured [value] from the sums of the kind [flags] says.
  void unbin(int flags, double value) => _addBin(flags, -value, -1);

  void clearSums() {
    _sums.fillRange(0, _kMeasureBins, 0);
    _counts.fillRange(0, _kMeasureBins, 0);
  }

  // ---- Debug counters -----------------------------------------------------

  /// Item offsets moved so far by measurements of other items.
  int debugOffsetsShifted = 0;

  /// Per-item layout arrays allocated so far.
  int debugItemArraysAllocated = 0;
}
