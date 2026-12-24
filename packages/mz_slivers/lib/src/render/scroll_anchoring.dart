// ignore_for_file: cascade_invocations

/// @docImport 'package:mz_slivers/src/widgets/extent_easing.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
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

  // The scroll position's pixels, the extents of this list and of what comes
  // before it, and the viewport's, in the last layout that reported its
  // geometry ([recordReport]).
  double? _lastPixels;
  double? _lastExtent;
  double _lastPrecedingExtent = 0;
  double _lastViewportExtent = 0;

  /// [move], how far the scroll position's pixels go, as this list's scroll
  /// offset correction, and the other way round: the viewport applies the
  /// correction of a sliver before its center against the scroll direction.
  double asCorrection(double move) =>
      constraints.growthDirection == .reverse ? -move : move;

  /// [move] limited so that the scroll position stays in the scroll range this
  /// layout's extent gives, as the scroll physics clamp a scroll: as far as
  /// this list knows, if a sliver comes after it ([_range]).
  double moveWithinRange(double move) {
    final range = _range();
    if (range == null) return move;
    final (:pixels, :start, :end, known: _) = range;
    if (pixels + move > end) return end - pixels;
    if (pixels >= start && pixels + move < start) return start - pixels;
    return move;
  }

  /// The scroll correction of a pass that moved the row it holds by
  /// [correction]: the view follows the row, up to the end of the scroll range.
  /// With 0 it brings back a view that is past the end.
  ///
  /// Only the viewport knows the range, once every sliver is laid out. The
  /// scroll physics then clamp a position that has not moved since the last
  /// layout ([RangeMaintainingScrollPhysics]). They leave one that a jump, a
  /// drag, a fling or a correction moved where it is: past an end that came up
  /// in that layout, the view would be blank while it springs back.
  ///
  /// The last list of a viewport knows the end too, and brings the view back to
  /// it. A list with other content after it cannot tell how far that reaches
  /// now: it follows its row up to the end as the last layout left it, but
  /// leaves it to the physics, or to the last list, to bring the view back.
  /// Only a jump shows none of the rows on screen before. It goes back by what
  /// measuring its rows took off this list, so that the list's end and what
  /// follows it are where the jump put them.
  ///
  /// An eased extent pins the end itself ([MzExtentEasing]), and an
  /// overscroll the user made stays the physics' to settle.
  double correctionWithinRange(double correction) {
    final bounded = moveWithinRange(correction);
    if (bounded >= correction || _range()!.known) return bounded;
    if (_laterListKnowsEnd()) return correction;
    if (bounded >= 0) return bounded;
    final moved = scrollPosition!.pixels - (_lastPixels ?? 0);
    if (moved == 0) return 0;
    if (moved.abs() <= constraints.viewportMainAxisExtent) return correction;
    return math.min(
      correction,
      math.max(bounded, items.totalExtent - extentToldTo),
    );
  }

  /// This list's extent before the pass being laid out measures any row.
  double extentToldTo = 0;

  /// Whether the scroll position is past the end of the scroll range that this
  /// layout's extent gives, if this list knows it: the rows got fewer (or
  /// lower) while the view showed the end, and the physics have not clamped the
  /// position yet.
  ///
  /// False for an overscroll the user made, and with extent easing (it pins the
  /// end itself).
  bool pastRangeEnd() => switch (_range()) {
    (:final pixels, start: _, :final end, known: true) => pixels > end + kEps,
    _ => false,
  };

  // The scroll position and the scroll range this layout's extent gives, as
  // this list's corrections count ([asCorrection]); null when unknown, past an
  // overscroll the user made, or with extent easing.
  //
  // Its end is [known] when nothing but padding comes after this list, as the
  // viewport will work it out ([RenderViewport.performLayout]). Otherwise it
  // takes what comes after the list as the last layout left it.
  ({double pixels, double start, double end, bool known})? _range() {
    final position = scrollPosition;
    if (extentEasingState != null ||
        position == null ||
        !position.hasPixels ||
        !position.hasContentDimensions) {
      return null;
    }
    final forward = constraints.growthDirection == .forward;
    final pixels = asCorrection(position.pixels);
    final (start, lastEnd) = forward
        ? (position.minScrollExtent, position.maxScrollExtent)
        : (-position.maxScrollExtent, -position.minScrollExtent);
    // Only a scroll overshoots the range, and a finger can hold it there
    // ([ScrollPosition.hold]): the last layout was past the end then too. The
    // corrections of a frame can take the position past the end that the last
    // layout told it.
    final last = _lastPixels;
    final held = last != null && asCorrection(last) > lastEnd + kEps;
    if (pixels > lastEnd + kEps &&
        (held || position.isScrollingNotifier.value)) {
      return null;
    }
    final padding = _paddingAfter();
    final double end;
    if (padding != null) {
      final viewport = enclosingViewport;
      final anchor = viewport is RenderViewport ? viewport.anchor : 0.0;
      end =
          constraints.precedingScrollExtent +
          items.totalExtent +
          padding -
          constraints.viewportMainAxisExtent * (forward ? 1 - anchor : anchor);
    } else if (_lastExtent case final last?) {
      end =
          lastEnd +
          constraints.precedingScrollExtent -
          _lastPrecedingExtent +
          items.totalExtent -
          last;
    } else {
      return null;
    }
    // The range reaches the viewport's center, whatever the list's extent.
    return (
      pixels: pixels,
      start: start,
      end: math.max(0, end),
      known: padding != null,
    );
  }

  // The padding between the end of this list and the end of its viewport's
  // content; null if a sliver, or something unknown, comes after it.
  double? _paddingAfter() {
    final forward = constraints.growthDirection == .forward;
    var padding = 0.0;
    for (RenderObject node = this; ; node = node.parent!) {
      final sliver = node as RenderSliver;
      switch (node.parent) {
        case final RenderViewportBase<dynamic> viewport:
          final next = forward
              ? viewport.childAfter(sliver)
              : viewport.childBefore(sliver);
          return next == null ? padding : null;
        case final RenderSliverMainAxisGroup group:
          final next = forward
              ? group.childAfter(sliver)
              : group.childBefore(sliver);
          if (next != null) return null;
        case final RenderSliverEdgeInsetsPadding parent:
          padding += parent.afterPadding;
        case RenderProxySliver():
          break;
        default:
          return null;
      }
    }
  }

  // Whether another such list ends the viewport's content: it lays out after
  // this one, and knows the end then.
  bool _laterListKnowsEnd() {
    final forward = constraints.growthDirection == .forward;
    RenderObject? last = enclosingViewport;
    while (last != null && last is! MzScrollAnchoring) {
      last = switch (last) {
        RenderViewportBase<dynamic>(:final firstChild, :final lastChild) ||
        RenderSliverMainAxisGroup(
          :final firstChild,
          :final lastChild,
        ) => forward ? lastChild : firstChild,
        // Its list lays out, but its geometry reaches no viewport.
        RenderSliverOffstage(offstage: true) => null,
        RenderSliverEdgeInsetsPadding(:final child) ||
        RenderProxySliver(:final child) => child,
        _ => null,
      };
    }
    return last is MzScrollAnchoring && last.extentEasingState == null;
  }

  /// Records where the view and the list's end are, as this layout reports its
  /// geometry.
  void recordReport() {
    _lastExtent = items.totalExtent;
    _lastPrecedingExtent = constraints.precedingScrollExtent;
    _lastViewportExtent = constraints.viewportMainAxisExtent;
    final position = scrollPosition;
    _lastPixels = position != null && position.hasPixels
        ? position.pixels
        : null;
  }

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
    final last = _lastPixels;
    if (last == null || !attached) return false;
    final offset = scrollPosition;
    return offset != null &&
        offset.hasPixels &&
        offset.isScrollingNotifier.value &&
        (offset.pixels - last).abs() > _lastViewportExtent;
  }

  /// The correction that keeps the held anchor [held] at its offset, or
  /// null when there is none (or its item is gone).
  double? heldCorrection((int, double)? held) => switch (held) {
    (final index, final offset) when index < itemCount =>
      items.offsetAt(index) - offset,
    _ => null,
  };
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
