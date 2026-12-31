// ignore_for_file: cascade_invocations, one step per line

/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/render/pin_chains.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/render/scroll_anchoring.dart';

// Distance (logical pixels) under which a reveal counts as landed.
const double _kRevealTolerance = 0.5;

/// Pin-aware reveal of a [RenderMzSliver]'s items: [showOnScreen],
/// [revealItem], and the corrections that place the item from measured
/// positions.
///
/// A reveal is recorded, not run, where it is asked: [revealItem] keeps
/// its target and, when the item is not in place by the last layout, marks
/// this list for layout. That layout makes the first move from the
/// positions it computes, before any item builds at the old offset: a
/// scroll offset correction (as [RenderSliverList] corrects an estimate,
/// rendering/sliver_list.dart), or, for an animated reveal, schedules
/// [ScrollPosition.animateTo] after the frame ([_afterFrame]) so
/// `ScrollStartNotification` and `isScrollingNotifier` never fire inside
/// `performLayout()`.
///
/// A layout moves only its own viewport's offset. The enclosing scroll
/// views took their offsets for the frame before this list laid out, so
/// they scroll after it, in a post-frame callback, as `EditableText` shows
/// its caret on screen after the frame that laid it out
/// (`_scheduleShowCaretOnScreen`, [SchedulerBinding.addPostFrameCallback]).
/// That is the reveal's one step outside a layout ([_afterFrame]).
@internal
mixin MzSliverReveal on RenderMzSliverBase, MzScrollAnchoring, MzPinChains {
  /// Returns whether item [index] is the one a reveal is placing
  /// ([MzSliverState.revealIndex], [MzSliverState.ensureVisible]): it mounts in
  /// the reveal's layout whatever the mount pacing, so a focus moved to it
  /// lands in that frame.
  bool isRevealItem(int index) =>
      index == fillAnchor || _pendingReveal?.item == index;

  /// Stops the reveal in flight, as the list leaves the tree.
  void cancelReveal() {
    _stopRevealWait();
    _pendingReveal = null;
    _askedPastItems = null;
    if (_reveal case final reveal?) _endReveal(reveal);
  }

  /// Whether a reveal waits for the layouts that place its item.
  bool get revealPending => _pendingReveal != null;

  /// The item the pending reveal places, or null.
  int? get pendingRevealItem => _pendingReveal?.item;

  // The reveal in flight, as a [ScrollPosition] has one activity: a newer
  // reveal replaces it and completes its future, as
  // [ScrollPosition.beginActivity] disposes the activity it replaces (a
  // [DrivenScrollActivity] completes its `done` future then).
  _Reveal? _reveal;

  // Starts [reveal] in place of the reveal in flight, which ends.
  void _beginReveal(_Reveal reveal) {
    final previous = _reveal;
    _reveal = reveal;
    previous?.end();
  }

  // Ends [reveal] if it is the reveal in flight: it placed its item, gave
  // way to a scroll, or can no longer run. A newer reveal has ended it
  // already.
  void _endReveal(_Reveal reveal) {
    if (!identical(reveal, _reveal)) return;
    _reveal = null;
    reveal.end();
  }

  // A reveal asked for an item past the items this list laid out: the
  // target recorded for this list's next layout, which [revealItem]
  // marks, as [_pendingReveal] is the target of a reveal in flight. That
  // layout reveals the item if its data has it (a reveal asked with the
  // data that brings it, [adoptRevealItem]) and forgets it either way.
  _Reveal? _askedPastItems;

  /// Makes the reveal asked for an item past the items this list laid out
  /// ([_askedPastItems]) the reveal in flight, when the data this layout lays
  /// out has its item.
  ///
  /// Called as a layout pass starts, before it reads the items it shows.
  void adoptRevealItem() {
    final reveal = _askedPastItems;
    if (reveal == null) return;
    _askedPastItems = null;
    if (reveal.item >= itemCount || !canReveal) return;
    _stopRevealWait();
    _beginReveal(reveal);
    fillAnchor = reveal.item;
    final offset = enclosingViewport!.offset;
    if (offset is ScrollPosition && offset.isScrollingNotifier.value) {
      _revealWhenScrollEnds(offset, reveal);
      return;
    }
    _pendingReveal = reveal
      ..moved = false
      ..extent = geometry?.scrollExtent ?? 0;
  }

  /// The first move of a reveal asked while this layout was pending (new
  /// data, the list's first layout, a layout callback above the list, a
  /// build), from the positions this pass computed, before any item builds
  /// at the old offset: a scroll correction, so the item shows in this
  /// frame; 0 when there is none.
  ///
  /// An animated reveal returns 0 and starts [ScrollPosition.animateTo]
  /// after this frame ([_afterFrame]) alongside enclosing scroll views, so
  /// `ScrollStartNotification` and `isScrollingNotifier` never fire during
  /// `performLayout()`.
  double revealFirstMove() {
    final pending = _pendingReveal;
    if (pending == null || pending.moved) return 0;
    pending.moved = true;
    if (!revealLive()) return 0;
    final move = _revealMove(pending);
    if (move == 0) return 0;
    if (pending.duration == .zero && acceptsScrollOffsetCorrection) {
      pending.correctedInLayout = true;
      return asCorrection(move);
    }
    _moveRevealAfterFrame(pending, move);
    return 0;
  }

  // Schedules [pending]'s scroll move of [move] after the current frame,
  // used for animated reveals and for parent slivers that drop
  // [SliverGeometry.scrollOffsetCorrection].
  void _moveRevealAfterFrame(_Reveal pending, double move) {
    _pendingReveal = null;
    final viewport = enclosingViewport!;
    final offset = viewport.offset;
    final target = offset.pixels + move;
    _afterFrame(pending, () {
      if (!offset.hasPixels ||
          (offset is ScrollPosition && offset.isScrollingNotifier.value)) {
        _endReveal(pending);
        return;
      }
      final moved = _moveTo(offset, target, pending);
      _revealPredictedInAncestors(viewport, pending, target);
      _afterRevealAnimation(offset, moved, target, pending);
    });
  }

  /// Whether every sliver between this one and its [enclosingViewport]
  /// propagates [SliverGeometry.scrollOffsetCorrection].
  ///
  /// Flutter's [RenderSliverConstrainedCrossAxis] and
  /// [RenderSliverCrossAxisGroup] drop it and collapse a correction-only
  /// geometry to zero extent.
  bool get acceptsScrollOffsetCorrection {
    var node = parent;
    while (node != null && node is! RenderAbstractViewport) {
      if (node is RenderSliverConstrainedCrossAxis ||
          node is RenderSliverCrossAxisGroup) {
        return false;
      }
      node = node.parent;
    }
    return true;
  }

  // [ViewportOffset.moveTo] with [pending]'s duration and curve. The
  // target is in the scroll range already ([_revealTarget]): in a layout,
  // the range this list's new extent makes, which the viewport sets only
  // after this list laid out, so the position must not clamp it to the
  // range it has.
  Future<void> _moveTo(ViewportOffset offset, double target, _Reveal pending) {
    final maxViewports = pending.maxAnimatedViewports;
    if (pending.duration != .zero &&
        maxViewports != null &&
        maxViewports.isFinite &&
        maxViewports > 0) {
      final maxDistance = constraints.viewportMainAxisExtent * maxViewports;
      final delta = target - offset.pixels;
      if (maxDistance > 0 && delta.abs() > maxDistance) {
        final start = delta > 0 ? target - maxDistance : target + maxDistance;
        offset.correctBy(start - offset.pixels);
      }
    }
    return offset.moveTo(
      target,
      duration: pending.duration,
      curve: pending.curve,
      clamp: false,
    );
  }

  // Runs [step] for [reveal] after this frame, while [reveal] is the
  // reveal in flight and this list is attached: the one step of a reveal
  // outside a layout, for the enclosing scroll views, which a layout may
  // not move. `EditableText._scheduleShowCaretOnScreen` shows the caret in
  // its enclosing scroll views the same way. A reveal asked between
  // frames asks for the frame ([SchedulerBinding.ensureVisualUpdate]), as
  // a [ScrollPosition] that moves does.
  void _afterFrame(_Reveal reveal, VoidCallback step) {
    final scheduler = SchedulerBinding.instance;
    scheduler.addPostFrameCallback((_) {
      if (!identical(reveal, _reveal) || !attached) return;
      step();
    }, debugLabel: 'MzSliverReveal.afterFrame');
    scheduler.ensureVisualUpdate();
  }

  // Once the animation of [moving] to [target] ends (in the frame of its
  // last tick), corrects from the positions it measured. An animation
  // that ends elsewhere was stopped by a scroll that took over (the user,
  // a `jumpTo`): the reveal gives way, as one that a scroll overtakes does
  // ([revealLive]).
  void _afterRevealAnimation(
    ViewportOffset offset,
    Future<void> moved,
    double target,
    _Reveal moving,
  ) {
    unawaited(
      moved.whenComplete(() {
        if (!identical(moving, _reveal)) return;
        if (!attached || !offset.hasPixels) {
          _endReveal(moving);
          return;
        }
        final p = offset.pixels;
        final clamped =
            offset is ScrollPosition &&
            offset.hasContentDimensions &&
            !offset.isScrollingNotifier.value &&
            ((target > offset.maxScrollExtent &&
                    (p - offset.maxScrollExtent).abs() <= _kRevealTolerance) ||
                (target < offset.minScrollExtent &&
                    (p - offset.minScrollExtent).abs() <= _kRevealTolerance));
        if (!clamped && (p - target).abs() > _kRevealTolerance) {
          _endReveal(moving);
        } else {
          _awaitRevealLayout(moving);
        }
      }),
    );
  }

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    var walker = descendant == this ? null : descendant;
    while (walker != null && walker.parent != this) {
      walker = walker.parent;
    }
    final pd = (walker is RenderBox) ? walker.parentData : null;
    if (pd is! MzSliverParentData || pd.itemIndex < 0) {
      super.showOnScreen(
        descendant: descendant,
        rect: rect,
        duration: duration,
        curve: curve,
      );
      return;
    }
    final itemChild = walker! as RenderBox;
    // The part of the item to show, in the item child's coordinates: the
    // requested rect (an editable's caret), else the descendant's bounds.
    // Null shows the whole item.
    final target = identical(descendant, itemChild)
        ? rect
        : MatrixUtils.transformRect(
            descendant!.getTransformTo(itemChild),
            rect ?? descendant.paintBounds,
          );
    // A pinned item already sits at the viewport edge: when the rect shows
    // there (not under the opposite pinned chain), only the enclosing
    // viewports may need to scroll.
    if (pd.isPinned && _pinnedRectVisible(itemChild, pd, target)) {
      if (enclosingViewport case final viewport?) {
        _revealInAncestors(
          viewport,
          _Reveal(
            item: pd.itemIndex,
            duration: duration,
            curve: curve,
            alignment: null,
            rect: target,
          ),
        );
      }
      return;
    }
    unawaited(
      revealItem(pd.itemIndex, rect: target, duration: duration, curve: curve),
    );
  }

  // Whether [rect] (in [child]'s coordinates, null for all of it) of the
  // pinned [child] is inside the band its pin chain leaves visible: below
  // the leading chain for a footer, above the trailing chain for a header.
  //
  // What reaches past the child (the margin an `EditableText` asks for around
  // its caret) is no part of it, and no scroll shows it beside a pinned child.
  bool _pinnedRectVisible(RenderBox child, MzSliverParentData pd, Rect? rect) {
    final (start, end) = _mainRange(
      rect?.intersect(Offset.zero & child.size),
      child.size,
    );
    final top = pd.mainAxisOffset - constraints.scrollOffset;
    final isHeader = compiledIndex.isPinnedHeaderAt(pd.itemIndex);
    final bandStart = isHeader ? constraints.overlap : activeLeadingExtent;
    final bandEnd =
        (geometry?.paintExtent ?? 0) - (isHeader ? activeTrailingExtent : 0);
    return top + start >= bandStart - _kRevealTolerance &&
        top + end <= bandEnd + _kRevealTolerance;
  }

  // The main-axis span of [rect] (in an item child's coordinates, null for
  // all of it) as distances from the item's leading edge in scroll terms,
  // for a child of [size].
  (double, double) _mainRange(Rect? rect, Size size) {
    final vertical = constraints.axis == .vertical;
    final extent = vertical ? size.height : size.width;
    if (rect == null) return (0, extent);
    final reversed = axisDirectionIsReversed(paintAxisDirection);
    final lo = vertical ? rect.top : rect.left;
    final hi = vertical ? rect.bottom : rect.right;
    return reversed ? (extent - hi, extent - lo) : (lo, hi);
  }

  /// Pin-aware scroll-to-reveal.
  ///
  /// Accounts for both leading and trailing active chain extents — fills the
  /// gap `getOffsetToReveal` can't express via
  /// `maxScrollObstructionExtentBefore` — and for the slivers pinned before
  /// this one in its viewport ([obstructionBefore]).
  ///
  /// Once this list's viewport shows the item (or can scroll no further),
  /// the enclosing viewports scroll the least distance that shows it, as
  /// with [RenderObject.showOnScreen]: a shrink-wrapped list in a page that
  /// scrolls as a whole scrolls the page.
  ///
  /// The first move targets offsets that may still be estimates (items
  /// never measured, an end of list from an estimated total). The layout at
  /// the new position re-reads the positions it measured and corrects the
  /// scroll offset within the same frame, as long as each pass makes
  /// progress ([revealCorrection]), so the item first shows where
  /// requested.
  ///
  /// With a [rect] (in the item child's coordinates), only that part of the
  /// item is revealed, as [RenderViewportBase.getOffsetToReveal] reveals a
  /// rect: the caret of an editable in an item taller than the viewport
  /// lands in view.
  ///
  /// The reveal moves nothing where it is asked (see [MzSliverReveal]):
  /// this list's next layout makes its first move, by correcting its
  /// viewport's scroll offset (as viewports correct offsets in layout), or
  /// by starting an animated reveal's animation with that frame as its
  /// start. The enclosing scroll views, which took their offsets for that
  /// frame before this list laid out, scroll after the frame, from where
  /// the layout placed it (`EditableText` shows its caret on screen after
  /// the frame that laid it out the same way,
  /// `_scheduleShowCaretOnScreen`).
  ///
  /// An [itemIndex] past the items this list laid out completes at once
  /// and moves nothing, unless this list's next layout, which it marks,
  /// brings the item (a reveal asked with the data that brings it): that
  /// layout reveals it ([adoptRevealItem]).
  ///
  /// When [duration] is non-zero and [maxAnimatedViewports] is provided, a
  /// jump farther than `maxAnimatedViewports` viewports first shifts the
  /// scroll offset via [ViewportOffset.correctBy] to that distance before the
  /// target and animates only the remaining stretch.
  ///
  /// The returned future completes when the reveal ends: the layout that
  /// placed the item ran its last correction (at the end of the animation
  /// when [duration] is non-zero), or the reveal stopped (a newer reveal
  /// replaced it, a scroll the reveal did not start took over, the item
  /// went away, the list left the tree). It never completes with an error.
  Future<void> revealItem(
    int itemIndex, {
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
    double? alignment,
    Rect? rect,
    double? maxAnimatedViewports,
  }) {
    final reveal = _Reveal(
      item: itemIndex,
      duration: animates && duration > .zero ? duration : .zero,
      curve: curve,
      alignment: alignment != null && alignment.isFinite ? alignment : null,
      rect: rect,
      maxAnimatedViewports:
          maxAnimatedViewports != null &&
              maxAnimatedViewports.isFinite &&
              maxAnimatedViewports > 0
          ? maxAnimatedViewports
          : null,
    );
    if (canReveal && itemIndex >= itemCount) {
      // Not an item of the data this list laid out: done, and the reveal in
      // flight goes on, unless the next layout's data has the item
      // ([adoptRevealItem]).
      _askedPastItems = reveal;
      markNeedsLayout();
      reveal.end();
      return reveal.done;
    }
    _askedPastItems = null;
    _stopRevealWait();
    _beginReveal(reveal);
    if (!canReveal || itemIndex < 0) {
      _endReveal(reveal);
      return reveal.done;
    }
    fillAnchor = itemIndex;
    _awaitFirstMove(reveal);
    return reveal.done;
  }

  /// Scrolls to the page after item [index], or to the one before it unless
  /// [forward], and returns the items the focus may go to there. See
  /// [MzSliverState.revealPage].
  Future<List<int>>? revealPage(int index, {required bool forward}) {
    if (!canReveal || _geometryStale || index < 0 || index >= itemCount) {
      return null;
    }
    final (start, end) = _shownBand();
    final size = end - start;
    if (size <= _kRevealTolerance) {
      return revealItem(index).then((_) => [index]);
    }
    final beyond = itemBox(
      forward
          ? firstItemIntersecting(end + _kRevealTolerance)
          : math.max(0, lastItemIntersecting(start - _kRevealTolerance)),
    );
    if (forward
        ? beyond.mainEnd <= end + _kRevealTolerance
        : beyond.main >= start - _kRevealTolerance) {
      final page = _pageItems(index, start, end, forward: forward);
      return page.isEmpty ? null : Future.value(page);
    }
    // Where the two pages meet: at the item, or at the edge of the view when it
    // cuts the item off there or does not show it.
    final from = itemBox(index);
    final shows =
        from.mainEnd > start + _kRevealTolerance &&
        from.main < end - _kRevealTolerance;
    final line = forward
        ? (shows ? math.min(from.mainEnd, end) : end)
        : (shows ? math.max(from.main, start) : start);
    final next = forward
        ? firstItemIntersecting(line + _kRevealTolerance)
        : math.max(0, lastItemIntersecting(line - _kRevealTolerance));
    if (enclosingViewport!.offset
        case ScrollPosition(
          hasContentDimensions: true,
          :final minScrollExtent,
          :final maxScrollExtent,
        )
        when minScrollExtent == maxScrollExtent) {
      // The view shows the whole list, so every item is measured. What scrolls
      // is a view around it, no further than the page's last item needs.
      final (pageStart, pageEnd) = forward
          ? (line, line + size)
          : (line - size, line);
      final page = _pageItems(index, pageStart, pageEnd, forward: forward);
      final last = page.isEmpty ? index : page.first;
      final box = itemBox(last);
      return revealItem(
        last,
        rect: _partOf(
          last,
          math.max(box.main, pageStart),
          math.min(box.mainEnd, pageEnd),
        ),
      ).then((_) => page);
    }
    // An item the view cut off shows whole on the page, unless it fills the
    // view or lies beside others that end elsewhere.
    final box = itemBox(next);
    final edge = forward ? box.main : box.mainEnd;
    final isCut = line == (forward ? end : start);
    final fits = (forward ? edge - start : end - edge) > _kRevealTolerance;
    final follows = (forward ? edge - line : line - edge) >= -_kRevealTolerance;
    final at = sliverLayout.offsetsMonotonic && (follows || isCut && fits)
        ? edge
        : line;
    return revealItem(
      next,
      alignment: forward ? 0 : 1,
      rect: itemMeasured(next) ? _partOf(next, at, at) : null,
    ).then((_) {
      if (!canReveal || _geometryStale || geometry == null) return const [];
      final (start, end) = _shownBand();
      return _pageItems(index, start, end, forward: forward);
    });
  }

  // The items that show between [start] and [end] (offsets of this list) and
  // lie after item [index] ([forward]) or before it if that shows too: those
  // that show whole first, of these the ones of its column, and of these the
  // farthest from it.
  List<int> _pageItems(
    int index,
    double start,
    double end, {
    required bool forward,
  }) {
    final from = itemBox(index);
    double ahead(int i) => (itemBox(i).main - from.main) * (forward ? 1 : -1);
    bool shows(int i) {
      final box = itemBox(i);
      return box.mainEnd > start + _kRevealTolerance &&
          box.main < end - _kRevealTolerance;
    }

    // 0 for an item that shows whole, 1 for one that is cut off.
    int cut(int i) {
      final box = itemBox(i);
      return box.main < start - _kRevealTolerance ||
              box.mainEnd > end + _kRevealTolerance
          ? 1
          : 0;
    }

    // How far item [i] is from the column of item [index]: 0 inside it.
    double aside(int i) {
      final box = itemBox(i);
      final shared =
          math.min(box.crossEnd, from.crossEnd) -
          math.max(box.cross, from.cross);
      return shared > _kRevealTolerance ? 0 : 1 - shared;
    }

    final isShown = shows(index);
    final last = lastItemIntersecting(end);
    return [
      for (var i = firstItemIntersecting(start); i <= last; i++)
        if (shows(i) && (!isShown || ahead(i) > _kRevealTolerance)) i,
    ]..sort((a, b) {
      for (final order in [
        cut(a) - cut(b),
        aside(a).compareTo(aside(b)),
        ahead(b).compareTo(ahead(a)),
      ]) {
        if (order != 0) return order;
      }
      return a - b;
    });
  }

  // What lies between [start] and [end] (offsets of this list), in the
  // coordinates of the child of item [index].
  Rect _partOf(int index, double start, double end) {
    final box = itemBox(index);
    final (from, to) = axisDirectionIsReversed(paintAxisDirection)
        ? (box.mainEnd - end, box.mainEnd - start)
        : (start - box.main, end - box.main);
    final cross = box.crossEnd - box.cross;
    return constraints.axis == .vertical
        ? .fromLTRB(0, from, cross, to)
        : .fromLTRB(from, 0, to, cross);
  }

  // Where what shows of this list between its pinned items starts and ends, in
  // its own offsets. A scroll view around the list may cut more off than its
  // own does.
  (double, double) _shownBand() {
    final extent = geometry!.paintExtent;
    var start = math.max(constraints.overlap, activeLeadingExtent);
    var end = extent - activeTrailingExtent;
    for (
      var view = RenderAbstractViewport.maybeOf(enclosingViewport!.parent);
      view != null;
      view = RenderAbstractViewport.maybeOf(view.parent)
    ) {
      final seen = MatrixUtils.inverseTransformRect(
        getTransformTo(view),
        view.paintBounds,
      );
      final (from, to) = switch (paintAxisDirection) {
        .down => (seen.top, seen.bottom),
        .up => (extent - seen.bottom, extent - seen.top),
        .right => (seen.left, seen.right),
        .left => (extent - seen.right, extent - seen.left),
      };
      start = math.max(start, from);
      end = math.min(end, to);
    }
    return (constraints.scrollOffset + start, constraints.scrollOffset + end);
  }

  /// Whether this list can scroll items into view: it is attached under a
  /// [RenderViewportBase] (directly or through sliver groups).
  bool get canReveal => attached && enclosingViewport != null;

  // Hands [reveal]'s first move to this list's next layout (see
  // [MzSliverReveal]), which it marks.
  //
  // A scroll in flight plays out first ([_revealWhenScrollEnds]): the
  // reveal does not stomp on a programmatic `ensureVisible(duration:)`,
  // and a finger that lands before it ends makes the reveal give way.
  //
  // An item in place by the last layout lays nothing out (a key that
  // moves the focus to a row on screen): the reveal is done, and only the
  // enclosing scroll views may still have to show it, after the frame
  // ([_afterFrame]).
  void _awaitFirstMove(_Reveal reveal) {
    final offset = enclosingViewport?.offset;
    if (offset is ScrollPosition && offset.isScrollingNotifier.value) {
      _revealWhenScrollEnds(offset, reveal);
      return;
    }
    if (_inPlace(reveal)) {
      final asked = offset?.pixels;
      _afterFrame(reveal, () {
        // A scroll since (a jumpTo, the user) is not the reveal's to undo.
        if (enclosingViewport case final viewport?
            when viewport.offset.pixels == asked) {
          _revealInAncestors(viewport, reveal);
        }
        _endReveal(reveal);
      });
      return;
    }
    _awaitRevealLayout(reveal..moved = false);
  }

  // Whether the item geometry waits for a layout: new data, an edit, or
  // the list's first layout.
  bool get _geometryStale => layoutDirty || items.length != itemCount;

  // Whether [reveal]'s item sits where it asked by the last layout's
  // positions, measured: its first move moves nothing in this list.
  bool _inPlace(_Reveal reveal) {
    final item = reveal.item;
    if (!canReveal ||
        item < 0 ||
        item >= itemCount ||
        _geometryStale ||
        !itemMeasured(item)) {
      return false;
    }
    final pixels = enclosingViewport!.offset.pixels;
    final result = _revealTarget(reveal, pixels);
    return result == null || (result.target - pixels).abs() <= result.tolerance;
  }

  // The first move of [reveal] after the scroll it waited for, from
  // positions that may still be estimates. The layout at the new position
  // places the item from the positions it measures ([revealCorrection]).
  void _revealStep(_Reveal reveal) {
    if (!identical(reveal, _reveal)) return;
    final itemIndex = reveal.item;
    final viewport = attached ? enclosingViewport : null;
    if (viewport == null ||
        !viewport.offset.hasPixels ||
        itemIndex < 0 ||
        itemIndex >= itemCount) {
      _endReveal(reveal);
      return;
    }
    final offset = viewport.offset;

    // A scroll in flight (an animation, the user's drag or fling) plays out
    // first: the reveal does not stomp on a programmatic
    // ensureVisible(duration: 300ms). It starts as that scroll ends.
    if (offset is ScrollPosition && offset.isScrollingNotifier.value) {
      _revealWhenScrollEnds(offset, reveal);
      return;
    }

    // New data, or the list's first layout, waits for the layout: the
    // offsets do not describe the items yet. That layout makes the first
    // move, from the positions it computes, so the item shows in its
    // frame; an animated reveal starts there, with that frame as its start
    // ([revealFirstMove]).
    if (_geometryStale) {
      _awaitRevealLayout(reveal..moved = false);
      return;
    }

    final pixels = offset.pixels;
    final result = _revealTarget(reveal, pixels);
    if (result == null || (result.target - pixels).abs() <= result.tolerance) {
      // In place by measured positions: done. By estimates only: the
      // layout that measures the item places it.
      if (itemMeasured(itemIndex)) {
        _revealInAncestors(viewport, reveal);
        _endReveal(reveal);
      } else {
        _revealPredictedInAncestors(viewport, reveal, pixels);
        _awaitRevealLayout(reveal);
      }
      return;
    }
    // A minimal reveal corrects towards the edge its first move picked: a
    // item that measures smaller than estimated would otherwise stop
    // anywhere in the band.
    final target = result.target;
    reveal.leadingEdge = result.leadingEdge;
    final moved = _moveTo(offset, target, reveal);
    // The enclosing viewports scroll along, with the same duration, to
    // where the item is headed.
    _revealPredictedInAncestors(viewport, reveal, target);
    if (reveal.duration == .zero) {
      _awaitRevealLayout(reveal);
    } else {
      _afterRevealAnimation(offset, moved, target, reveal);
    }
  }

  // The scroll position whose scroll in flight a reveal waits for, and
  // the listener that starts the reveal when it ends.
  ScrollPosition? _revealWaitPosition;
  VoidCallback? _revealWaitListener;

  // Makes [reveal]'s first move when the scroll in flight on [position]
  // ends. A
  // finger that lands on the list ends it too, and takes the scroll: the
  // reveal gives way, as one that a scroll overtakes does ([revealLive]).
  // Moving the list then would also start a scroll inside the call that
  // takes hold, under the finger.
  //
  // The scroll ends after the frame's last tick (an animation's or a
  // fling's end), inside its viewport's layout (new content dimensions
  // settle a fling: [ScrollPosition.applyContentDimensions],
  // `applyNewDimensions`, `goIdle`), or between frames (a finger lifts).
  // When the scroll moved the list since its last layout, this frame's
  // layout is still to come: the reveal scrolls at once, and the
  // enclosing scroll views follow in the same frame. So does an animated
  // reveal otherwise: [ScrollPosition.animateTo] moves nothing until its
  // first tick, so it may start even inside a viewport's layout, and
  // takes that frame as its start. A reveal without an animation, whose
  // scroll ended where nothing may be marked or moved (a viewport's
  // layout), jumps after the frame instead ([_afterFrame]).
  void _revealWhenScrollEnds(ScrollPosition position, _Reveal reveal) {
    _stopRevealWait();
    _scrolledSinceLayout = false;
    void listener() {
      if (position.isScrollingNotifier.value) return;
      _stopRevealWait();
      // Only the position's activity tells a hold from a scroll's end:
      // the finger never reaches the list (the scroll view ignores
      // pointers while an animation drives it), and global pointer routes
      // hear it only after the drag recognizer took hold.
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      if (position.activity is HoldScrollActivity) {
        _endReveal(reveal);
        return;
      }
      if (!identical(reveal, _reveal)) return;
      if (_scrolledSinceLayout) {
        // The scroll moved the list since it last laid out: this frame's
        // layout is still to come (the scroll's last tick ended it), so the
        // reveal scrolls now, the enclosing scroll views with it, in the
        // frame the scroll ended in. Otherwise the scroll may have ended
        // inside a viewport layout (applyContentDimensions), so defer to
        // _afterFrame to avoid dispatching ScrollStartNotification in layout.
        _revealStep(reveal);
      } else {
        _afterFrame(reveal, () => _revealStep(reveal));
      }
    }

    _revealWaitPosition = position;
    _revealWaitListener = listener;
    position
      ..addListener(_heardScroll)
      ..isScrollingNotifier.addListener(listener);
  }

  // Whether the scroll a reveal waits for moved since this list's last
  // layout. The viewport lays out every sliver of it after its offset
  // moves (a correction in a layout moves it without telling anyone), so
  // while it is true, this frame's layout of the list is still to come
  // and a scroll may start.
  bool _scrolledSinceLayout = false;

  void _heardScroll() => _scrolledSinceLayout = true;

  @override
  void layout(Constraints constraints, {bool parentUsesSize = false}) {
    _scrolledSinceLayout = false;
    super.layout(constraints, parentUsesSize: parentUsesSize);
  }

  void _stopRevealWait() {
    final listener = _revealWaitListener;
    if (listener == null) return;
    _revealWaitPosition
      ?..removeListener(_heardScroll)
      ..isScrollingNotifier.removeListener(listener);
    _revealWaitPosition = null;
    _revealWaitListener = null;
  }

  // The reveal whose item the next layouts place (see [revealCorrection]).
  _Reveal? _pendingReveal;

  // Hands [pending] to this list's next layout.
  void _awaitRevealLayout(_Reveal pending) {
    if (!attached) _endReveal(pending);
    if (!identical(pending, _reveal) || !attached) return;
    // The viewport's scroll range counts this list at this extent until
    // the layout reports the extent it measures.
    pending.extent = geometry?.scrollExtent ?? 0;
    _pendingReveal = pending;
    markNeedsLayout();
  }

  /// Returns whether the pending reveal still applies; drops it when a newer
  /// reveal replaced it, its item is gone, or a scroll that started since it
  /// moved (the user, another animation) belongs to someone else.
  bool revealLive() {
    final pending = _pendingReveal!;
    final offset = enclosingViewport?.offset;
    if (identical(pending, _reveal) &&
        pending.item < itemCount &&
        offset != null &&
        !(offset is ScrollPosition && offset.isScrollingNotifier.value)) {
      return true;
    }
    _pendingReveal = null;
    // A reveal that a scroll overtakes in its first layout waits for no
    // scroll's end.
    if (identical(pending, _reveal)) _stopRevealWait();
    _endReveal(pending);
    return false;
  }

  // How far the scroll offset moves to bring [pending]'s item where it
  // asked, from this pass's positions and pins; zero when it sits there.
  double _revealMove(_Reveal pending) {
    final pixels = enclosingViewport!.offset.pixels;
    final result = _revealTarget(pending, pixels, baseExtent: pending.extent);
    if (pending.alignment == null) {
      pending.leadingEdge ??= result?.leadingEdge;
    }
    // An item near the end is revealed no further than the range's end
    // this pass measured, as the scroll physics would clamp it.
    if (result == null) return 0;
    final delta = asCorrection(
      moveWithinRange(asCorrection(result.target - pixels)),
    );
    return delta.abs() <= result.tolerance ? 0 : delta;
  }

  /// How far the pending reveal's correction moves this list's scroll
  /// offset, from this pass's positions; 0 without a pending reveal, or when
  /// the reveal moves after the frame ([acceptsScrollOffsetCorrection]).
  ///
  /// The layout measures the rows of the cache range that far away in the
  /// same pass, so the correction it then makes is final: the corrected
  /// pass finds them measured. `RenderSliverList` lays out the children up
  /// from its first one before it corrects its scroll offset the same way
  /// (rendering/sliver_list.dart).
  double revealRangeShift() {
    final pending = _pendingReveal;
    return pending == null || !acceptsScrollOffsetCorrection
        ? 0
        : asCorrection(_revealMove(pending));
  }

  /// The scroll offset correction that brings the pending reveal's item
  /// where it asked, from this pass's positions and pins; zero once it
  /// sits there.
  ///
  /// The viewport lays out again at the corrected offset in the same
  /// frame, so the item never shows where the estimates put it. An item
  /// this pass has not measured (a placeholder) waits for the layout that
  /// builds it.
  ///
  /// The reveal goes on while it makes progress: a pass that measured or
  /// read rows since the reveal's last pass (its measured count or this
  /// list's extent changed) may correct or wait again. A pass with nothing
  /// new would only repeat the last one, so the reveal stops where it is,
  /// as a viewport stops laying out once its slivers ask for no
  /// correction. The layout measures the rows the corrected pass shows in
  /// the pass that corrects ([revealRangeShift]), so a reveal settles in a
  /// pass or two; the viewport's own cycle limit bounds the rest.
  double revealCorrection() {
    final p = _pendingReveal!;
    final move = _revealMove(p);
    final measured = items.measuredItemCount;
    final extent = items.totalExtent;
    final progressed =
        measured != p.measuredAtLastPass || extent != p.extentAtLastPass;
    p
      ..measuredAtLastPass = measured
      ..extentAtLastPass = extent;
    final correction = asCorrection(move);
    final waiting = !itemMeasured(p.item) && itemChildren[p.item] != null;
    if (progressed && (correction != 0 || waiting)) {
      if (!acceptsScrollOffsetCorrection) {
        if (move != 0) _moveRevealAfterFrame(p, move);
        return 0;
      }
      if (correction != 0) p.correctedInLayout = true;
      return correction;
    }
    _pendingReveal = null;
    final viewport = enclosingViewport!;
    final told = p.ancestorRect;
    if (told != null) {
      if (RenderAbstractViewport.maybeOf(viewport.parent) == null) {
        _endReveal(p);
        return 0;
      }
      final placed = _itemRectInViewport(viewport, p, viewport.offset.pixels);
      if ((placed.topLeft - told.topLeft).distance <= _kRevealTolerance &&
          (placed.bottomRight - told.bottomRight).distance <=
              _kRevealTolerance) {
        _endReveal(p);
        return 0;
      }
    }
    _afterFrame(p, () {
      if (enclosingViewport case final viewport?) {
        final offset = viewport.offset;
        if (p.correctedInLayout && offset is ScrollPosition) {
          offset.jumpTo(offset.pixels);
        }
        _revealInAncestors(viewport, p);
      }
      _endReveal(p);
    });
    return 0;
  }

  // Tells the render objects enclosing [viewport] to show where
  // [reveal]'s item will be once [viewport] scrolls to [pixels], from this
  // list's current positions, before the layout that places it: the
  // enclosing viewports scroll in the same frame (and with the same
  // animation) as [viewport], and so does any box that shows its
  // descendants without being a viewport (one that lifts its child above
  // a phone's keyboard, say). The layout checks the item landed there
  // ([revealCorrection]).
  void _revealPredictedInAncestors(
    RenderViewportBase<dynamic> viewport,
    _Reveal reveal,
    double pixels,
  ) {
    final parent = viewport.parent;
    if (parent == null) return;
    final rect = reveal.ancestorRect = _itemRectInViewport(
      viewport,
      reveal,
      pixels,
    );
    parent.showOnScreen(
      descendant: viewport,
      rect: rect,
      duration: reveal.duration,
      curve: reveal.curve,
    );
  }

  // Where [reveal]'s item (only its rect, in the item child's
  // coordinates, when given) sits in [viewport]'s coordinates when
  // [viewport]'s scroll offset is [pixels], from this list's current
  // positions. Measured along the main axis as [_revealTarget] measures
  // it; the cross axis does not scroll.
  Rect _itemRectInViewport(
    RenderViewportBase<dynamic> viewport,
    _Reveal reveal,
    double pixels,
  ) {
    final _Reveal(item: itemIndex, :rect) = reveal;
    final vertical = constraints.axis == .vertical;
    final (naturalY, h) = _itemSpan(itemIndex, rect);
    var crossStart = items.crossOffsetOf(itemIndex);
    // The item store's extents, not the child's size: this runs in this
    // list's layout too, where only a child laid out for its parent's use
    // may be measured, and the store holds what the layout measured.
    var crossExtent = items.crossExtentOf(itemIndex);
    if (rect != null) {
      crossStart += vertical ? rect.left : rect.top;
      crossExtent = vertical ? rect.width : rect.height;
    }
    final viewportExtent = constraints.viewportMainAxisExtent;
    final top = _frameTop(viewport, naturalY, pixels);
    final flipped = axisDirectionIsReversed(paintAxisDirection);
    final mainStart = flipped ? viewportExtent - top - h : top;
    final origin = MatrixUtils.transformPoint(getTransformTo(viewport), .zero);
    return vertical
        ? .fromLTWH(origin.dx + crossStart, mainStart, crossExtent, h)
        : .fromLTWH(mainStart, origin.dy + crossStart, h, crossExtent);
  }

  // The main-axis offset and extent of item [itemIndex], or of [rect] of
  // it (in the item child's coordinates) when given.
  (double, double) _itemSpan(int itemIndex, Rect? rect) {
    final offset = items.offsetAt(itemIndex);
    final extent = items.extentAt(itemIndex);
    if (rect == null) return (offset, extent);
    // The item's measured extent, not its child's size (see
    // [_itemRectInViewport]); only the main axis is read.
    final size = constraints.axis == .vertical
        ? Size(0, extent)
        : Size(extent, 0);
    final (start, end) = _mainRange(rect, size);
    return (offset + start, end - start);
  }

  // Where the main-axis offset [naturalY] of this sliver is in
  // [viewport] scrolled to [pixels], in the slivers' frame: from the
  // viewport's edge this sliver grows from (the leading edge after the
  // center, the trailing edge before it). A [RenderViewport] puts scroll
  // offset zero `anchor` of the way from its leading edge, and scrolling
  // forward moves slivers before the center away from their edge.
  double _frameTop(
    RenderViewportBase<dynamic> viewport,
    double naturalY,
    double pixels,
  ) {
    final reverse = constraints.growthDirection == .reverse;
    final anchor = viewport is RenderViewport ? viewport.anchor : 0.0;
    final zero =
        (reverse ? 1 - anchor : anchor) * constraints.viewportMainAxisExtent;
    final global = constraints.precedingScrollExtent + naturalY;
    return reverse ? zero + global + pixels : zero + global - pixels;
  }

  // Asks the viewports enclosing [viewport] to show [reveal]'s item,
  // which [viewport] shows as far as it can scroll.
  //
  // [RenderObject.showOnScreen] from [viewport]'s parent: each enclosing
  // viewport scrolls the least distance that shows the item (clear of the
  // slivers pinned in it) and passes the rest up, as
  // [Scrollable.ensureVisible] walks every enclosing scrollable.
  // [viewport] itself is skipped: its [RenderViewportBase.showOnScreen]
  // would place the item by [RenderViewportBase.getOffsetToReveal], which
  // does not know this list's pinned chains.
  //
  // The reveal's rect is the part of the item to show, in the item child's
  // coordinates; null shows all of it.
  void _revealInAncestors(
    RenderViewportBase<dynamic> viewport,
    _Reveal reveal,
  ) {
    final _Reveal(item: itemIndex, :rect, :duration, :curve) = reveal;
    final parent = viewport.parent;
    final child = itemChildren[itemIndex];
    if (parent == null || child == null || !child.hasSize) return;
    final inViewport = MatrixUtils.transformRect(
      child.getTransformTo(viewport),
      rect ?? Offset.zero & child.size,
    );
    parent.showOnScreen(
      descendant: viewport,
      rect: inViewport,
      duration: duration,
      curve: curve,
    );
  }

  // Scroll offset that reveals [reveal]'s item from the current offsets,
  // or null when it is already in the unobstructed band and alignment
  // and leading edge are null. With an alignment, or when the scroll
  // range is known, the target is clamped to the scroll range.
  //
  // Without an alignment, the item goes to the nearer edge of the band:
  // the leading one (in the slivers' frame) when it is before the band,
  // else the trailing one. The result's `leadingEdge` tells which (null
  // with an alignment). A leading edge given picks the edge instead,
  // even for an item inside the band. Within `tolerance` of the target the item
  // counts as landed: [_kRevealTolerance], but none while a footer covers the
  // item that lets go on the way.
  //
  // The item is measured where the viewport lays it out, in either growth
  // direction (after or before the center) and for any
  // [RenderViewport.anchor].
  //
  // With a rect (in the item child's coordinates), only that part of the
  // item is revealed; the pinned chains taken into account stay the
  // item's.
  //
  // [extentShift] is how much this list's extent grew since the viewport
  // last set its scroll range, which the target is clamped to: during a
  // layout, rows measured since then move its end.
  ({double target, bool? leadingEdge, double tolerance})? _revealTarget(
    _Reveal reveal,
    double pixels, {
    double? baseExtent,
  }) {
    final _Reveal(item: i, :alignment, :rect, :leadingEdge) = reveal;
    final viewport = enclosingViewport!;
    final offset = viewport.offset;
    final (naturalY, h) = _itemSpan(i, rect);
    final extentShift = baseExtent == null
        ? 0.0
        : items.totalExtent - baseExtent;
    final vpExtent = constraints.viewportMainAxisExtent;
    final overlap = constraints.overlap;
    final obstruction = math.max(overlap, obstructionBefore());
    final reverse = constraints.growthDirection == .reverse;
    final anchor = viewport is RenderViewport ? viewport.anchor : 0.0;
    final itemTop = _frameTop(viewport, naturalY, pixels);
    final itemBottom = itemTop + h;
    final scrolled = -_frameTop(viewport, 0, pixels);
    // What the footers cover at the end of the view once this list moved by
    // [move], from the items' positions.
    double trailingAfter(double move) {
      final start = scrolled + move;
      computeActiveChains(
        math.max(0, start),
        remaining:
            constraints.remainingPaintExtent +
            math.min(0, start) -
            math.min(0, scrolled),
      );
      return chainTrailing;
    }

    var toLeading = leadingEdge;
    if (alignment == null && toLeading == null) {
      final bandEnd = vpExtent - trailingAfter(0);
      final leadingExt = math.max(0, chainLeading - overlap) + obstruction;
      final topIn = itemTop >= leadingExt - _kRevealTolerance;
      final bottomIn = itemBottom <= bandEnd + _kRevealTolerance;
      if (topIn && bottomIn) return null;
      if (h > bandEnd - leadingExt &&
          ((topIn && itemTop <= leadingExt + _kRevealTolerance) ||
              (bottomIn && itemBottom >= bandEnd - _kRevealTolerance))) {
        return null;
      }
      toLeading = itemTop < leadingExt;
    }
    var targetLead = obstruction;
    if (compiledIndex.hasHeaders && i < compiledIndex.itemCount) {
      var cur = compiledIndex.pinParentAt(i);
      if (cur < 0) {
        final k = headerPositionOf(i);
        final headers = compiledIndex.headerIndices;
        if (!(k < headers.length && headers[k] == i) && k > 0) {
          cur = headers[k - 1];
          while (compiledIndex.pinParentAt(cur) >= 0) {
            cur = compiledIndex.pinParentAt(cur);
          }
          if (pinEndOf(cur) <= i) cur = -1;
        }
      }
      targetLead += chainExtentOver(cur);
    }
    double moveAbove(double trailing) {
      final top = alignment != null
          ? targetLead +
                (reverse ? 1 - alignment : alignment) *
                    (vpExtent - targetLead - trailing - h)
          : toLeading!
          ? targetLead
          : vpExtent - trailing - h;
      return itemTop -
          (alignment == null && h <= vpExtent
              ? math.min(top, vpExtent - h)
              : top);
    }

    // Whether the footers after [move] ask the item to go no further. One may
    // be the item itself.
    bool suits(double move) =>
        moveAbove(trailingAfter(move)) <= move + _kRevealTolerance ||
        activeFooterByDepth.contains(i);

    // Which footers cover the end depends on the move: the more they cover,
    // the further it goes, and the further it goes, the less they grow. So
    // one move suits the footers it leads to, and halving finds it.
    var move = moveAbove(0);
    var tolerance = _kRevealTolerance;
    if (compiledIndex.hasFooters) {
      if (!suits(0)) tolerance = kEps;
      var short = move;
      move = moveAbove(vpExtent);
      for (
        var half = (short + move) / 2;
        move - short > kEps && half > short && half < move;
        half = (short + move) / 2
      ) {
        moveAbove(trailingAfter(half)) > half ? short = half : move = half;
      }
      // The footers there tell the move without the rounding of the halves,
      // unless one lets go right there. Those just before tell it if that one
      // came to its own place, below the item. If it left all at once, it
      // covers the item before: the item clears it by the tolerance, out of
      // reach of rounding.
      final exact = moveAbove(trailingAfter(move));
      if (suits(exact)) {
        move = exact;
      } else {
        final before = moveAbove(trailingAfter(short));
        move = math.min(before, move + _kRevealTolerance);
      }
      computeActiveChains(constraints.scrollOffset);
    }
    final target = reverse ? pixels - move : pixels + move;
    if (offset is ScrollPosition && offset.hasContentDimensions) {
      var min = offset.minScrollExtent;
      var max = offset.maxScrollExtent;
      if (reverse) {
        min = math.min(max, min - extentShift);
      } else {
        max = math.max(min, max + extentShift);
      }
      return (
        target: target.clamp(min, max),
        leadingEdge: toLeading,
        tolerance: tolerance,
      );
    }
    if (offset is ScrollPosition) {
      final end = constraints.precedingScrollExtent + items.totalExtent;
      final clamped = reverse
          ? target.clamp(math.min(0, anchor * vpExtent - end), 0)
          : target.clamp(0, math.max(0, end - (1 - anchor) * vpExtent));
      return (
        target: clamped.toDouble(),
        leadingEdge: toLeading,
        tolerance: tolerance,
      );
    }
    return (target: target, leadingEdge: toLeading, tolerance: tolerance);
  }
}

// A reveal asked for ([RenderMzSliver.revealItem]): what it reveals, and
// the future it returned, completed when it ends, as a
// [DrivenScrollActivity] completes its `done` future when it ends or is
// replaced.
class _Reveal {
  _Reveal({
    required this.item,
    required this.duration,
    required this.curve,
    required this.alignment,
    required this.rect,
    this.maxAnimatedViewports,
  });

  final int item;
  final Duration duration;
  final Curve curve;
  final double? alignment;
  final Rect? rect;
  final double? maxAnimatedViewports;

  final Completer<void> _done = Completer<void>();

  /// Completes when the reveal ends ([end]).
  Future<void> get done => _done.future;

  /// Ends the reveal: [done] completes, once.
  void end() {
    if (!_done.isCompleted) _done.complete();
  }

  // The state of the move that waits for the layouts that place [item]
  // from measured positions ([MzSliverReveal.revealCorrection]).

  /// Whether the first move without an [alignment] brought the item to the
  /// leading edge of the unobstructed band (`null` with an alignment or while
  /// already in view).
  bool? leadingEdge;

  /// Whether the scroll offset made the reveal's first move.
  ///
  /// False for a reveal whose first move is the next layout's or the next
  /// frame's.
  bool moved = true;

  /// Where the reveal told the enclosing viewports the item would be, in
  /// its viewport's coordinates; null when it told them nothing.
  Rect? ancestorRect;

  /// This list's scroll extent when the viewport last set its scroll range.
  double extent = 0;

  /// This list's measured item count and extent at the reveal's last pass
  /// ([MzSliverReveal.revealCorrection]): a pass that changed neither made no
  /// progress.
  ///
  /// Null before its first pass.
  int? measuredAtLastPass;
  double? extentAtLastPass;

  /// Whether a layout moved the list for this reveal with a scroll offset
  /// correction, which its position did not hear as a scroll.
  bool correctedInLayout = false;
}
