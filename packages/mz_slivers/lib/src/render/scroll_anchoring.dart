// ignore_for_file: cascade_invocations

/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';

/// Keeps the content in place through data changes and measurements of
/// a [RenderMzSliver]: the held anchor (a data change records one in an
/// [MzScrollAnchor]), corrections bounded by the scroll range, and jump
/// detection.
@internal
mixin MzScrollAnchoring on RenderMzSliverBase {
  /// The resolved anchor (new index, natural offset) held until the items
  /// before it are measured: rows the anchoring correction counted at
  /// their estimated extent can measure differently, and must not move it.
  (int, double)? anchorHeld;

  // ---- Scroll jumps ----------------------------------------------------

  double? lastLayoutScrollOffset;

  /// The scroll extent and the preceding scroll extent of the last layout
  /// that reported its geometry, for [correctionWithinRange].
  double? lastReportedExtent;
  double lastPrecedingExtent = 0;

  /// Whether a layout since the last one that reported its geometry asked
  /// for a scroll correction: the scroll physics then leave the position
  /// out of range, and [rangeEndCorrection] brings it back.
  bool correctedSinceReport = false;

  /// The correction that brings a position past the end of the range back
  /// to it, after this frame's corrections moved it ([correctionWithinRange])
  /// and this layout's rows, measured shorter, then moved the end up.
  double rangeEndCorrection() {
    final last = lastReportedExtent;
    if (!correctedSinceReport ||
        last == null ||
        items.totalExtent >= last - kEps) {
      return 0;
    }
    final correction = _boundedCorrection(0);
    return correction < -kEps ? correction : 0;
  }

  /// [correction] limited so the corrected scroll position does not pass
  /// the end of the scroll range this layout's extent gives.
  ///
  /// A correction moves the position's pixels, and the scroll physics keep
  /// a position whose pixels moved where it is, out of range or not
  /// ([RangeMaintainingScrollPhysics]): when the list's end comes up past
  /// the viewport's end (fewer rows, rows measured shorter near the end),
  /// a correction that keeps the rows above in place would leave the view
  /// past the end, blank, for the frames the position springs back. The
  /// range's end moves with this list's extent and the content before it;
  /// the content after the list is taken as unchanged, so the bound is
  /// never below the true end.
  double correctionWithinRange(double correction) {
    if (correction == 0) return 0;
    final bounded = _boundedCorrection(correction);
    if (bounded != 0) correctedSinceReport = true;
    return bounded;
  }

  /// Returns whether the scroll position is past the end of the scroll range
  /// this layout's extent gives, as [correctionWithinRange] bounds it: the rows
  /// got fewer (or shorter) while the view showed the end, and the physics have
  /// not clamped the position yet.
  ///
  /// False for an overscroll the user made, and with extent easing (it pins the
  /// end itself).
  bool pastRangeEnd() {
    final end = _rangeEnd();
    return end != null && scrollPosition!.pixels > end + kEps;
  }

  /// How far the scroll position is from the end of the scroll range this
  /// layout's extent gives ([pastRangeEnd]); 0 when unknown.
  double rangeEndShift() => switch (_rangeEnd()) {
    final end? => end - scrollPosition!.pixels,
    null => 0,
  };

  // The end of the scroll range this layout's extent gives, the content
  // after the list taken as unchanged; null when unknown, past an
  // overscroll the user made, or with extent easing.
  double? _rangeEnd() {
    final last = lastReportedExtent;
    if (last == null ||
        extentEasingState != null ||
        constraints.growthDirection != .forward) {
      return null;
    }
    final position = scrollPosition;
    if (position == null ||
        !position.hasPixels ||
        !position.hasContentDimensions) {
      return null;
    }
    final max = position.maxScrollExtent;
    if (position.pixels > max + kEps) return null;
    return math.max(
      position.minScrollExtent,
      max +
          constraints.precedingScrollExtent -
          lastPrecedingExtent +
          items.totalExtent -
          last,
    );
  }

  double _boundedCorrection(double correction) {
    // An eased extent pins the end itself ([MzExtentEasing]), and an
    // overscroll the user made stays the physics' to settle.
    final end = _rangeEnd();
    if (end == null) return correction;
    final position = scrollPosition!;
    final pixels = position.pixels;
    final min = position.minScrollExtent;
    if (pixels + correction > end) return end - pixels;
    if (pixels >= min && pixels + correction < min) return min - pixels;
    return correction;
  }

  // The scroll position's pixels and the viewport extent at the last
  // layout, for [userJumpPending].
  double? _lastLayoutPixels;
  double _lastViewportExtent = 0;

  /// Whether the scroll offset moved more than a viewport since the last
  /// layout, while the user is scrolling (`user`: a scrollbar thumb drag, a
  /// fast fling) or not (`programmatic`: `jumpTo`,
  /// [MzSliverState.revealIndex]); programmatic jumps build real items.
  ///
  /// Records [scrollOffset] as the last layout's.
  ///
  /// A user jump leaves the cache area unbuilt, and a scroll that stops
  /// there brings no layout of its own: the list lays out again as the
  /// scroll ends ([_scrollEnded]), to build its cache area as
  /// `RenderSliverList` does in every layout, the way Flutter's floating
  /// header snaps when `isScrollingNotifier` turns false.
  ({bool user, bool programmatic}) scrollJump(
    double scrollOffset,
    double viewportExtent,
  ) {
    final last = lastLayoutScrollOffset;
    lastLayoutScrollOffset = scrollOffset;
    if (last == null || (scrollOffset - last).abs() <= viewportExtent) {
      return (user: false, programmatic: false);
    }
    final scrolling = scrollPosition?.isScrollingNotifier;
    if (!(scrolling?.value ?? false)) return (user: false, programmatic: true);
    stopScrollEndWait();
    _scrollEnds = scrolling!..addListener(_scrollEnded);
    return (user: true, programmatic: false);
  }

  // The `isScrollingNotifier` of the scroll a jump the user made is in,
  // until it turns false (a [ValueNotifier] tells only changes).
  ValueNotifier<bool>? _scrollEnds;
  bool _scrollEndRelayoutPending = false;

  void _scrollEnded() {
    stopScrollEndWait();
    if (!attached) return;
    final binding = SchedulerBinding.instance;
    final inPersistent = binding.schedulerPhase == .persistentCallbacks;
    if ((owner?.debugDoingLayout ?? false) || inPersistent) {
      if (_scrollEndRelayoutPending) return;
      _scrollEndRelayoutPending = true;
      binding.addPostFrameCallback((_) {
        _scrollEndRelayoutPending = false;
        if (attached) markNeedsLayout();
      });
      if (!inPersistent) binding.scheduleFrame();
      return;
    }
    markNeedsLayout();
  }

  /// Stops waiting for the end of the scroll a jump was made in.
  void stopScrollEndWait() {
    _scrollEnds?.removeListener(_scrollEnded);
    _scrollEnds = null;
  }

  /// Whether the user scrolled more than a viewport since the last layout (a
  /// scrollbar thumb drag), so the next layout is a jump that replaces the
  /// mounted window.
  ///
  /// Read before that layout, at the start of a frame.
  bool get userJumpPending {
    final last = _lastLayoutPixels;
    if (last == null || !attached) return false;
    final offset = scrollPosition;
    return offset != null &&
        offset.hasPixels &&
        offset.isScrollingNotifier.value &&
        (offset.pixels - last).abs() > _lastViewportExtent;
  }

  /// Records the scroll position's pixels for [userJumpPending].
  void recordLayoutPixels(double viewportExtent) {
    final offset = scrollPosition;
    _lastLayoutPixels = offset != null && offset.hasPixels
        ? offset.pixels
        : null;
    _lastViewportExtent = viewportExtent;
  }

  /// The correction that keeps the held anchor [held] at its offset, or
  /// null when there is none (or its item is gone).
  double? heldCorrection((int, double)? held) => switch (held) {
    (final index, final offset) when index < itemCount =>
      items.offsetAt(index) - offset,
    _ => null,
  };

  // Same-index anchor recorded when a new dataVersion drops unmounted
  // measurements while scrollAnchoring is off: keeps visible rows still if
  // their indices did not shift.
  (RenderBox, int, double, double)? _reestimateAnchor;

  /// Records the first visible non-pinned row before a `dataVersion` change
  /// discards unmounted measurements while `scrollAnchoring` is disabled.
  void recordReestimateAnchor() {
    if (layoutDirty || geometry == null) return;
    _reestimateAnchor = null;
    final scrollOffset = constraints.scrollOffset;
    if (scrollOffset <= 0 || items.length != itemCount) return;
    final visibleEnd = scrollOffset + constraints.remainingPaintExtent;
    for (var i = firstItemIntersecting(scrollOffset); i < itemCount; i++) {
      final top = items.offsetAt(i);
      if (top >= visibleEnd) break;
      if (compiledIndex.flagsAt(i) != 0 ||
          top + items.extentAt(i) <= scrollOffset) {
        continue;
      }
      if (itemChildren[i] case final box?) {
        _reestimateAnchor = (box, i, top, scrollOffset);
        return;
      }
    }
  }

  /// Resolves the same-index re-estimation anchor if the recorded row stayed
  /// at its exact index and the viewport did not jump away.
  double resolveReestimateAnchor() {
    final anchor = _reestimateAnchor;
    _reestimateAnchor = null;
    if (anchor == null) return 0;
    final (box, index, oldTop, recordedScroll) = anchor;
    final scrollOffset = constraints.scrollOffset;
    if (scrollOffset <= 0 ||
        (scrollOffset - recordedScroll).abs() > kEps ||
        !box.attached ||
        index >= itemCount ||
        pdOf(box).itemIndex != index ||
        !identical(itemChildren[index], box)) {
      return 0;
    }
    final top = items.offsetAt(index);
    if ((top - oldTop).abs() <= kEps) return 0;
    anchorHeld = (index, top);
    return top - oldTop;
  }

  /// Drops any pending same-index re-estimation anchor.
  void clearReestimateAnchor() => _reestimateAnchor = null;
}

/// The anchor a data change records for [MzSliver.scrollAnchoring], held
/// by the renderer only while it is on
/// ([RenderMzSliver.scrollAnchoring]): the first visible row that stays
/// holds still.
@internal
final class MzScrollAnchor {
  /// Creates an [MzScrollAnchor] bound to [sliver].
  MzScrollAnchor(this.sliver);

  /// The list whose rows this holds still.
  final MzScrollAnchoring sliver;

  // The anchor and the items visible after it, as their boxes and
  // natural offsets, recorded before a data change and resolved by the
  // next layout. Later candidates stand in when earlier ones are removed.
  final List<(RenderBox?, double)> _anchors = [];

  // The mounted items around the candidates, nearest first: the ones
  // before the first candidate and the ones after the last. When every
  // candidate is removed, the item that now follows the nearest survivor
  // before them (or the nearest survivor after them) takes the first
  // candidate's place: the next survivor holds still.
  final List<RenderBox> _anchorsBefore = [];
  final List<RenderBox> _anchorsAfter = [];
  double _recordedScrollOffset = 0;

  /// Records the visible non-pinned items of the last layout before a new
  /// delegate replaces the list's: the first one that stays holds still.
  ///
  /// Only the visible ones: a row the user cannot see holds nothing in place.
  void record() {
    // Keep already-recorded anchors if another data update arrives before
    // performLayout() runs.
    if (sliver.layoutDirty || sliver.geometry == null) return;
    clear();
    sliver.anchorHeld = null;
    final scrollOffset = sliver.constraints.scrollOffset;
    if (scrollOffset <= 0 || sliver.items.length != sliver.itemCount) return;
    _recordedScrollOffset = scrollOffset;
    final visibleEnd = scrollOffset + sliver.constraints.remainingPaintExtent;
    var i = sliver.firstItemIntersecting(scrollOffset);
    for (; i < sliver.itemCount; i++) {
      final top = sliver.items.offsetAt(i);
      if (top >= visibleEnd) break;
      if (sliver.compiledIndex.flagsAt(i) != 0 ||
          top + sliver.items.extentAt(i) <= scrollOffset) {
        continue;
      }
      _anchors.add((sliver.itemChildren[i], top));
    }
    final first = _anchors.isEmpty ? null : _anchors.first.$1;
    final last = _anchors.isEmpty ? null : _anchors.last.$1;
    if (first == null || last == null) return;
    final firstIndex = pdOf(first).itemIndex;
    final lastIndex = pdOf(last).itemIndex;
    for (var j = firstIndex - 1; j >= 0; j--) {
      final box = sliver.itemChildren[j];
      if (box == null) break;
      _anchorsBefore.add(box);
    }
    for (var j = lastIndex + 1; j < sliver.itemCount; j++) {
      final box = sliver.itemChildren[j];
      if (box == null) break;
      _anchorsAfter.add(box);
    }
  }

  /// Scroll correction keeping the first surviving anchor in place, or 0.
  double resolve() {
    if (_anchors.isEmpty) return 0;
    // The list's start is at or past the leading edge now (the view jumped
    // back over it in this frame): no row is scrolled past, so none holds
    // still, as when the anchor was recorded. A correction here would not
    // change this list's constraints either, so the viewport would keep
    // reading it from a layout it skips.
    final scrollOffset = sliver.constraints.scrollOffset;
    if (scrollOffset <= 0 ||
        (scrollOffset - _recordedScrollOffset).abs() > kEps) {
      clear();
      return 0;
    }
    try {
      for (final (box, offset) in _anchors) {
        final index = _indexOfBox(box);
        if (index >= 0 && index < sliver.itemCount) {
          final top = sliver.items.offsetAt(index);
          sliver.anchorHeld = (index, top);
          return top - offset;
        }
      }
      // Every candidate is gone: the next survivor takes the first one's
      // place.
      final offset = _anchors.first.$2;
      int? next;
      for (final box in _anchorsBefore) {
        final index = _indexOfBox(box);
        if (index >= 0) {
          next = index + 1;
          break;
        }
      }
      if (next == null) {
        for (final box in _anchorsAfter) {
          final index = _indexOfBox(box);
          if (index >= 0) {
            next = index;
            break;
          }
        }
      }
      if (next == null || next >= sliver.itemCount) return 0;
      final top = sliver.items.offsetAt(next);
      sliver.anchorHeld = (next, top);
      return top - offset;
    } finally {
      clear();
    }
  }

  /// Drops any recorded anchor references.
  void clear() {
    _anchors.clear();
    _anchorsBefore.clear();
    _anchorsAfter.clear();
  }

  // The index the row element moved [box] to, or -1 when it left.
  // Anchors are visible rows, so mounted: the element remapped them (by
  // their keys) before this layout.
  int _indexOfBox(RenderBox? box) {
    if (box == null || !box.attached) return -1;
    final index = pdOf(box).itemIndex;
    return index >= 0 && identical(sliver.itemChildren[index], box)
        ? index
        : -1;
  }
}
