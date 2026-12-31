/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';

/// The pinned header and footer chains of a [RenderMzSliver]: which
/// headers and footers are active at a scroll offset, where they pin,
/// and how much of the viewport they cover.
@internal
mixin MzPinChains on RenderMzSliverBase {
  // ---- Depth-indexed active chains (built per frame) -------------------
  Int32List activeHeaderByDepth = Int32List(0);
  Int32List activeFooterByDepth = Int32List(0);

  /// Active leading chain in item order (shallowest-first, so ascending item
  /// indices).
  ///
  /// Populated in Phase 5a.
  final List<int> pinnedHeaders = <int>[];

  /// Active trailing chain, shallowest-first: an outer group's footer closes
  /// after its inner ones, so descending item indices.
  ///
  /// Populated in Phase 5b.
  final List<int> pinnedFooters = <int>[];

  /// How many items this layout holds pinned.
  int get pinnedCount => pinnedHeaders.length + pinnedFooters.length;

  /// The [k]th held item in paint order: headers deepest first, then footers
  /// deepest first, so the shallowest of a chain paints on top and footers over
  /// headers where they meet.
  ///
  /// Hit testing walks it backward.
  int pinnedInPaintOrder(int k) {
    final headers = pinnedHeaders.length;
    return k < headers
        ? pinnedHeaders[headers - 1 - k]
        : pinnedFooters[pinnedFooters.length - 1 - (k - headers)];
  }

  // ---- Cached active-chain extents (exposed for reorder auto-scroll) ---
  double _activeLeadingExtent = 0;
  double _activeTrailingExtent = 0;
  double get activeLeadingExtent => _activeLeadingExtent;
  double get activeTrailingExtent => _activeTrailingExtent;

  /// What the chains [computeActiveChains] found cover at the start of the view
  /// ([SliverConstraints.overlap] included) and at its end.
  double chainLeading = 0;
  double chainTrailing = 0;

  // The measured header and footer that would take the last of the view where
  // the chains were last computed, or -1.
  int _headerLeftOut = -1;
  int _footerLeftOut = -1;

  /// Visits the items [computeActiveChains] needs mounted: those that pin, and
  /// the two left out for their extent, which may have changed since they were
  /// last measured.
  void visitChains(void Function(int item) visit) {
    for (var d = 0; d <= compiledIndex.maxPinDepth; d++) {
      if (activeHeaderByDepth[d] >= 0) visit(activeHeaderByDepth[d]);
      if (activeFooterByDepth[d] >= 0) visit(activeFooterByDepth[d]);
    }
    if (_headerLeftOut >= 0) visit(_headerLeftOut);
    if (_footerLeftOut >= 0) visit(_footerLeftOut);
  }

  // [item], or -1 if its extent is declared.
  int _ifMeasured(int item) => compiledIndex.declaredAt(item).isNaN ? item : -1;

  /// Fills `activeHeaderByDepth` / `activeFooterByDepth`, [chainLeading] and
  /// [chainTrailing] for the given scroll position, at which the list has
  /// [remaining] of the view (what it has now by default).
  ///
  /// Pure typed-array ops.
  ///
  /// Runs again when measurements move the items, so it leaves the
  /// membership sets to the pinning phases: an item it found active before
  /// the measurements may scroll with the rows after them, and must paint
  /// with them.
  void computeActiveChains(double scrollOffset, {double? remaining}) {
    final maxDepth = compiledIndex.maxPinDepth;
    chainLeading = constraints.overlap;
    chainTrailing = 0;
    _headerLeftOut = _footerLeftOut = -1;
    if (maxDepth < 0) return;

    activeHeaderByDepth.fillRange(0, maxDepth + 1, -1);
    activeFooterByDepth.fillRange(0, maxDepth + 1, -1);

    // The list's own visible end: content before it in the viewport
    // (a box, another list) leaves it less than the viewport. A list that
    // shows nothing, before the view or after it, pins nothing.
    final visible = remaining ?? constraints.remainingPaintExtent;
    if (visible <= kEps || scrollOffset >= items.totalExtent) return;

    // Headers — forward walk; latest header with naturalY ≤ scrollOffset +
    // stackedTop is active at depth D. Stacks from `constraints.overlap`
    // so the chain switches at the right scroll position when other pinned
    // slivers (a SliverAppBar) precede us.
    final span = _pinSpan();
    var headersTake = 0.0;
    if (compiledIndex.hasHeaders) {
      final headers = compiledIndex.headerIndices;
      final pinLine = scrollOffset + constraints.overlap;
      // Every header at or above the pin line pins at its depth, a later
      // one replacing the one before: the last of them and its ancestors
      // are the chain so far, and the walk goes on after it. Headers below
      // `limit` cannot reach any depth's stacked pin line.
      final last = _lastHeaderPositionAtOrAbove(pinLine);
      var from = 0;
      if (last >= 0) {
        _seedLeadingChain(headers[last]);
        from = last + 1;
      }
      final limit = pinLine + maxDepth * _maxHeaderExtent();
      var k = from;
      for (; k < headers.length; k++) {
        final i = headers[k];
        if (items.offsetAt(i) > limit) break;
        final depth = compiledIndex.depthAt(i);
        // A nested header pins only below its own parent: while a sibling
        // section of the parent is still pinned, it scrolls with the rows.
        if (depth > 0 &&
            activeHeaderByDepth[depth - 1] != compiledIndex.pinParentAt(i)) {
          continue;
        }
        var stackedTop = constraints.overlap;
        for (var d = 0; d < depth; d++) {
          final activeAtD = activeHeaderByDepth[d];
          if (activeAtD >= 0) stackedTop += items.extentAt(activeAtD);
        }
        if (items.offsetAt(i) <= scrollOffset + stackedTop) {
          activeHeaderByDepth.fillRange(depth, maxDepth + 1, -1);
          activeHeaderByDepth[depth] = i;
        }
      }
      assert(() {
        var seeded = 0;
        if (last >= 0 && from == last + 1) {
          for (
            var h = headers[last];
            h >= 0;
            h = compiledIndex.pinParentAt(h)
          ) {
            seeded++;
          }
        }
        debugChainHeadersVisited =
            seeded + k - from + (k < headers.length ? 1 : 0);
        return true;
      }(), 'counts the walk in debug builds');
      // The chain gives way once a header's section closed by a non-header
      // (an `itemAt` row, a loose header, or rows after a footer) has slid
      // completely behind its parent chain, or where a header would leave
      // no room for rows ([_pinFits]): that header and the deeper ones
      // release / scroll with their rows.
      var stackedTop = constraints.overlap;
      var coveredBottom = constraints.overlap;
      for (var d = 0; d <= maxDepth; d++) {
        final header = activeHeaderByDepth[d];
        if (header < 0) continue;
        final nextBoundary = compiledIndex.nextHeaderBoundaryOf(header);
        final end = sectionEnd(compiledIndex, header);
        final closedEarly = end < itemCount && end != nextBoundary;
        final fits = _pinFits(header, stackedTop - constraints.overlap, span);
        if (!fits) _headerLeftOut = _ifMeasured(header);
        if (!fits ||
            closedEarly &&
                items.offsetAt(end) - spaceBefore(end) - scrollOffset <=
                    coveredBottom) {
          activeHeaderByDepth.fillRange(d, maxDepth + 1, -1);
          break;
        }
        final pushY = _headerPushBoundaryY(header, end, nextBoundary);
        final h = items.extentAt(header);
        final bottom = pushY.isFinite
            ? math.min(stackedTop + h, pushY - scrollOffset)
            : stackedTop + h;
        coveredBottom = math.max(coveredBottom, bottom);
        stackedTop += h;
      }
      chainLeading = coveredBottom;
      headersTake = stackedTop - constraints.overlap;
    }

    if (compiledIndex.hasFooters) {
      final viewportBottom = scrollOffset + visible;
      final byDepth = compiledIndex.footersByDepth!;
      // Footers outside any section have no anchor: the list's start.
      final anchorMap = compiledIndex.anchorOfFooter;
      // Room taken at the bottom by the shallower active footers. Depths
      // ascend, so it accumulates.
      var stackedBottom = 0.0;
      for (final depth in compiledIndex.sortedFooterDepths) {
        final visibleBottom = viewportBottom - stackedBottom;
        // Footers at one depth are in item order, so their bottoms
        // (offset + extent) ascend: find the first footer still at or below
        // the viewport bottom, then check its anchor (or fall back to the
        // first remaining top-level footer at depth 0, whose anchor is 0).
        final footers = byDepth[depth]!;
        final k = firstBottomPast(footers, visibleBottom, strict: true);
        var candidate = -1;
        if (k < footers.length) {
          final f = footers[k];
          final a = anchorMap?[f];
          if ((a == null ? 0.0 : items.offsetAt(a)) < visibleBottom) {
            candidate = f;
          }
        }
        if (candidate == -1 && depth == 0 && visibleBottom > 0) {
          if (compiledIndex.topLevelFooters case final top?) {
            final t = firstBottomPast(top, visibleBottom, strict: true);
            if (t < top.length) candidate = top[t];
          }
        }
        if (candidate == -1) continue;
        final footerHeight = items.extentAt(candidate);
        final a = anchorMap?[candidate];
        // Beside the headers that pin in its own section, whole: those that
        // slide out for them are above its header, and it stays below.
        final headers =
            a == null || activeHeaderByDepth[compiledIndex.depthAt(a)] == a
            ? headersTake
            : chainExtentOver(a);
        if (!_pinFits(candidate, headers + stackedBottom, span)) {
          _footerLeftOut = _ifMeasured(candidate);
          break;
        }
        final anchorBottom = a == null
            ? 0.0
            : items.offsetAt(a) + items.extentAt(a);
        activeFooterByDepth[depth] = candidate;
        stackedBottom += _trailingPinRoom(
          visibleBottom,
          footerHeight,
          anchorBottom,
        );
      }
      chainTrailing = math.min(
        stackedBottom,
        math.max(0, visible - chainLeading),
      );
    }
  }

  // Sets [header] and its ancestors as the active leading chain. O(depth).
  void _seedLeadingChain(int header) {
    for (var a = header; a >= 0; a = compiledIndex.pinParentAt(a)) {
      activeHeaderByDepth[compiledIndex.depthAt(a)] = a;
    }
  }

  // Room an active footer [height] tall takes at the bottom of the pin
  // stack, whose top is [stackBottom]: all of it when pinned there, less
  // (or none) while its own section header ([anchorBottom]) holds it
  // lower. Deeper footers stack above that.
  static double _trailingPinRoom(
    double stackBottom,
    double height,
    double anchorBottom,
  ) {
    final top = math.max(stackBottom - height, anchorBottom);
    return (stackBottom - top).clamp(0.0, height);
  }

  // Position in [MzSliverIndex.headerIndices] of the last header whose
  // top is at or above [line], or -1.
  int _lastHeaderPositionAtOrAbove(double line) {
    final headers = compiledIndex.headerIndices;
    var lo = 0;
    var hi = headers.length;
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      items.offsetAt(headers[mid]) <= line ? lo = mid + 1 : hi = mid;
    }
    return lo - 1;
  }

  /// Position of header [item] in [MzSliverIndex.headerIndices].
  int headerPositionOf(int item) =>
      mzLowerBound(compiledIndex.headerIndices, item);

  /// Upper bound on header extents, for the active-chain walk window.
  ///
  /// Negative when stale.
  double maxHeaderExtentBound = -1;

  double _maxHeaderExtent() {
    if (maxHeaderExtentBound < 0) {
      var max = math.max(
        compiledIndex.maxHeaderDeclared,
        items.estimates[mzEstimateHeader],
      );
      for (final i in items.measuredItems()) {
        if (compiledIndex.isPinnedHeaderAt(i)) {
          max = math.max(max, items.extentAt(i));
        }
      }
      maxHeaderExtentBound = max;
    }
    return maxHeaderExtentBound;
  }

  /// The extent of the headers that pin over an item whose innermost enclosing
  /// header is [header] (-1 for none): [header] and its ancestors, from the
  /// outermost, up to the first that gives way ([_pinFits]) or that new data
  /// brought and no layout has placed yet.
  ///
  /// O(depth).
  double chainExtentOver(int header) {
    if (header < 0) return 0;
    final ancestors = <int>[];
    for (var a = header; a >= 0; a = compiledIndex.pinParentAt(a)) {
      ancestors.add(a);
    }
    final span = _pinSpan();
    var extent = 0.0;
    for (final a in ancestors.reversed) {
      if (a >= items.length || !_pinFits(a, extent, span)) break;
      extent += items.extentAt(a);
    }
    return extent;
  }

  // Whether [item], a header or footer, pins beside those that take [taken] of
  // the [span] ([_pinSpan]): as long as some of it stays for rows. Flutter's
  // own pinned slivers stay and clip, but a chain that covers the whole
  // viewport would hide every row at every offset. Only the item that would
  // take the last of the span gives way, with the deeper ones, and scrolls
  // with its rows.
  bool _pinFits(int item, double taken, double span) =>
      taken + items.extentAt(item) < span - kEps;

  // What the slivers pinned before this one leave of the viewport, the same
  // wherever the view is scrolled to: a chain that fits stays pinned as a bar
  // in front shrinks or slides, or as this list has yet to fill the viewport.
  double _pinSpan() => constraints.viewportMainAxisExtent - obstructionBefore();

  /// The extent the slivers before this one (in its viewport's growth order)
  /// cover at the viewport's leading edge once they are pinned:
  /// [RenderViewport.maxScrollObstructionExtentBefore] for this sliver,
  /// summed through the sliver groups between it and the viewport. A
  /// pinned `SliverAppBar` counts with its collapsed extent, as in
  /// [RenderViewportBase.getOffsetToReveal].
  ///
  /// A [RenderSliverOverlapInjector] counts with the extent of the
  /// [NestedScrollView] header it stands in for: the header covers that
  /// much of the inner viewport once the inner view scrolls.
  double obstructionBefore() {
    var extent = 0.0;
    RenderObject node = this;
    while (node is RenderSliver) {
      final parent = node.parent;
      if (parent == null) break;
      final center = parent is RenderViewport ? parent.center : null;
      final reverse = node.constraints.growthDirection == .reverse;
      // Forward, the slivers before this one in growth order precede it in
      // child order, back to the center. In reverse growth (before the
      // center) they follow it, up to the center.
      RenderObject? sibling = node;
      while (!(!reverse && identical(sibling, center))) {
        final data = sibling!.parentData;
        sibling = data is ContainerParentDataMixin<RenderSliver>
            ? (reverse ? data.nextSibling : data.previousSibling)
            : null;
        if (sibling == null || (reverse && identical(sibling, center))) {
          break;
        }
        assert(() {
          debugSliversVisited++;
          return true;
        }(), 'counts the walk in debug builds');
        extent += switch (sibling) {
          final RenderSliverOverlapInjector injector =>
            injector.handle.layoutExtent ?? 0,
          final RenderSliver sliver =>
            sliver.geometry?.maxScrollObstructionExtent ?? 0,
          _ => 0,
        };
      }
      if (parent is RenderAbstractViewport) break;
      node = parent;
    }
    return extent;
  }

  /// Slivers before this one that [obstructionBefore] looked at, in all.
  @visibleForTesting
  int debugSliversVisited = 0;

  /// Headers the last walk for the active leading chain looked at.
  @visibleForTesting
  int debugChainHeadersVisited = 0;

  // Natural main-axis offset where pinned [header] starts pushing off so its
  // trailing edge docks flush against it:
  //  * when the section has its own footer (pinned or loose), the footer's
  //    leading edge so header and footer dock cleanly without colliding;
  //  * otherwise the section's trailing edge (less trailing section spacing).
  double _headerPushBoundaryY(int header, int secEnd, int nextBoundary) {
    if (isOwnFooter(header, secEnd - 1)) return items.offsetAt(secEnd - 1);
    final boundary = nextBoundary >= 0 && nextBoundary < secEnd
        ? nextBoundary
        : secEnd;
    if (boundary < itemCount) {
      return items.offsetAt(boundary) - spaceBefore(boundary);
    }
    return pinChainSlidesIntoSibling
        ? double.infinity
        : items.totalExtent - spaceBefore(itemCount);
  }

  // Holds the mounted child of [item], if any, at main-axis offset [at],
  // and adds [item] to its [chain].
  void _pin(int item, double at, List<int> chain) {
    final pd = itemChildren[item]?.parentData as MzSliverParentData?;
    if (pd == null) return;
    pd
      ..mainAxisOffset = at
      ..isPinned = true
      ..pinnedAwayFromNatural = (at - items.offsetAt(item)).abs() > kEps;
    chain.add(item);
  }

  /// Pins the active chains [computeActiveChains] found: places each
  /// active header and footer, fills [pinnedHeaders] and [pinnedFooters]
  /// and their sets, and sets [activeLeadingExtent] and
  /// [activeTrailingExtent].
  void placePins({required double scrollOffset, required double paintExtent}) {
    final maxDepth = compiledIndex.maxPinDepth;
    final hasHeaders = compiledIndex.hasHeaders;
    final hasFooters = compiledIndex.hasFooters;
    // ---- Phase 5a: pin active headers.
    if (hasHeaders) {
      // Optional slide-into-sibling mode: shift the entire chain up by the
      // amount of viewport space the trailing sibling currently occupies.
      final chainShift = pinChainSlidesIntoSibling
          ? math.max(
              0,
              scrollOffset +
                  constraints.remainingPaintExtent -
                  items.totalExtent,
            )
          : 0.0;
      var stackedTop = constraints.overlap - chainShift;
      var coveredBottom = constraints.overlap;
      for (var d = 0; d <= maxDepth; d++) {
        final headerIndex = activeHeaderByDepth[d];
        if (headerIndex < 0) continue;
        final headerHeight = items.extentAt(headerIndex);
        final boundaryNaturalY = _headerPushBoundaryY(
          headerIndex,
          sectionEnd(compiledIndex, headerIndex),
          compiledIndex.nextHeaderBoundaryOf(headerIndex),
        );
        final boundaryViewportY = boundaryNaturalY - scrollOffset;
        final pushedTop = boundaryViewportY - headerHeight;
        var pinnedTop = pushedTop < stackedTop ? pushedTop : stackedTop;
        // A chain sliding into the sibling never lifts a header above its
        // own place: in a list shorter than the space left to it, the
        // header scrolls with its rows.
        if (chainShift > 0) {
          final naturalTop = items.offsetAt(headerIndex) - scrollOffset;
          if (pinnedTop < naturalTop) pinnedTop = naturalTop;
        }

        _pin(headerIndex, scrollOffset + pinnedTop, pinnedHeaders);
        final bottom = pinnedTop + headerHeight;
        if (bottom > coveredBottom) coveredBottom = bottom;
        stackedTop += headerHeight;
      }
      _activeLeadingExtent = math.max(0, coveredBottom);
    } else {
      _activeLeadingExtent = 0;
    }

    // ---- Phase 5b: pin active footers.
    if (hasFooters && paintExtent > kEps) {
      // Footers outside any section have no anchor: the list's start.
      final anchorMap = compiledIndex.anchorOfFooter;
      var stackedBottom = 0.0;
      for (var d = 0; d <= maxDepth; d++) {
        final footerIndex = activeFooterByDepth[d];
        if (footerIndex < 0) continue;
        final footerHeight = items.extentAt(footerIndex);
        final pinItemTop = paintExtent - stackedBottom - footerHeight;
        final a = anchorMap?[footerIndex];
        final anchorBottom =
            (a == null ? 0.0 : items.offsetAt(a) + items.extentAt(a)) -
            scrollOffset;
        // A list still scrolling into view may show less than its chains take:
        // the leading one then pushes the footers down, out of the view.
        final pinnedTop = math.max(
          math.max(pinItemTop, anchorBottom),
          _activeLeadingExtent,
        );
        final room = _trailingPinRoom(
          paintExtent - stackedBottom,
          footerHeight,
          anchorBottom,
        );
        _pin(footerIndex, scrollOffset + pinnedTop, pinnedFooters);
        stackedBottom += room;
      }
      _activeTrailingExtent = math.min(
        stackedBottom,
        math.max(0, paintExtent - _activeLeadingExtent),
      );
    } else {
      _activeTrailingExtent = 0;
    }
  }
}
