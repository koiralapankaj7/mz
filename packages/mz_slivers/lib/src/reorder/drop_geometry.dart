/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/reorder/config.dart';
import 'package:mz_slivers/src/reorder/types.dart';

/// Screen [Offset] with [main] along [axis] and [cross] across it.
@internal
Offset mzAxisOffset(Axis axis, double main, [double cross = 0]) =>
    axis == Axis.vertical ? Offset(cross, main) : Offset(main, cross);

/// The mounted items as the drop hit test sees them, in index order: each
/// item's index, where it is going (its natural rect plus its displacement
/// target, so an item sliding under the pointer does not flip the gap), and
/// whether the drag may land next to it.
///
/// One buffer per drag engine, filled again on every pointer move: typed
/// arrays that grow but are never reallocated per move, so a drag
/// allocates no list, record or rect per item.
@internal
final class MzDropItems {
  /// The number of items held.
  int length = 0;

  Int32List _index = Int32List(16);
  Uint8List _accepts = Uint8List(16);

  // Left, top, right and bottom of each item, four per item.
  Float64List _edges = Float64List(64);

  /// Forgets every item; the arrays stay for the next fill.
  void clear() => length = 0;

  /// Adds item [index] at [left], [top] with [width] and [height].
  void add(
    int index,
    double left,
    double top,
    double width,
    double height, {
    required bool accepts,
    bool pinned = false,
  }) {
    if (length == _index.length) {
      final grown = length * 2;
      _index = Int32List(grown)..setAll(0, _index);
      _accepts = Uint8List(grown)..setAll(0, _accepts);
      _edges = Float64List(grown * 4)..setAll(0, _edges);
    }
    _index[length] = index;
    _accepts[length] = (accepts ? 1 : 0) | (pinned ? 2 : 0);
    final e = length++ * 4;
    _edges
      ..[e] = left
      ..[e + 1] = top
      ..[e + 2] = left + width
      ..[e + 3] = top + height;
  }

  /// The item index of entry [i].
  int indexAt(int i) => _index[i];

  /// Returns whether the drag may land next to entry [i].
  bool acceptsAt(int i) => (_accepts[i] & 1) != 0;

  /// Returns whether entry [i] is a pinned header or footer (paints above
  /// scrolling).
  bool pinnedAt(int i) => (_accepts[i] & 2) != 0;

  /// Entry [i]'s start along [vertical]'s axis, and its end.
  double startAt(int i, {required bool vertical}) =>
      _edges[i * 4 + (vertical ? 1 : 0)];
  double endAt(int i, {required bool vertical}) =>
      _edges[i * 4 + (vertical ? 3 : 2)];

  /// Returns whether entry [i] holds [point], half-open, so a pointer on the
  /// line between two cells hits one of them.
  bool containsAt(int i, Offset point) {
    final e = i * 4;
    return point.dx >= _edges[e] &&
        point.dx < _edges[e + 2] &&
        point.dy >= _edges[e + 1] &&
        point.dy < _edges[e + 3];
  }
}

/// Where the drag in flight is, for [MzDropGeometry.insertIndex].
@internal
typedef MzDropProbe = ({
  /// The dragged item.
  int source,

  /// The gap the drag holds now.
  int gap,

  /// The scroll axis, and whether it runs against reading order.
  Axis axis,
  bool reverse,

  /// The proxy's rect and the pointer, in the items' coordinates.
  Rect proxy,
  Offset pointer,

  /// Whether the layout places items on both axes (grids, masonry).
  bool twoAxis,
});

/// The pure geometry of a reorder drop: where the gap goes for a pointer, what
/// a drop at a gap reports, and where sections end.
///
/// No state, no render objects: the drag engine reads the items and the index
/// and asks these.
@internal
abstract final class MzDropGeometry {
  /// The gap for [probe] over [items] (the mounted items, in index order),
  /// or null to keep the current one.
  ///
  /// One hit test for every layout:
  ///
  ///  * along one axis (lists), as Flutter's `SliverReorderableList`: the
  ///    proxy's leading edge over an item's first half opens the gap before
  ///    it, its trailing edge over an item's second half the gap after it,
  ///    and the proxy past an item moves the gap past it;
  ///  * on two axes (grids, masonry), the item under the pointer takes the
  ///    gap: before it when it comes before the source, after it when it
  ///    comes after. An item that does not accept the drag keeps the gap.
  ///
  /// [refine] adjusts a two-axis hit in a layout that reflows (masonry:
  /// the gap before a hovered tile can place the dragged one in another
  /// column). With [reflows], the pointer over the source's own preview
  /// (its place for the current gap) keeps the gap.
  static int? insertIndex(
    MzDropProbe probe,
    MzDropItems items, {
    int Function(int gap)? refine,
    bool reflows = false,
  }) {
    final count = items.length;
    if (probe.twoAxis) {
      var hit = -1;
      for (var i = 0; i < count; i++) {
        if (!items.containsAt(i, probe.pointer)) continue;
        if (items.pinnedAt(i)) {
          hit = i;
          break;
        }
        if (hit < 0) hit = i;
      }
      if (hit < 0) return null;
      final index = items.indexAt(hit);
      if (index == probe.source) return reflows ? null : probe.source;
      if (!items.acceptsAt(hit)) return null;
      final gap = index > probe.source ? index + 1 : index;
      return refine?.call(gap) ?? gap;
    }
    final vertical = probe.axis == .vertical;
    final p0 = vertical ? probe.proxy.top : probe.proxy.left;
    final p1 = p0 + (vertical ? probe.proxy.height : probe.proxy.width);
    final (proxyStart, proxyEnd) = probe.reverse ? (-p1, -p0) : (p0, p1);
    var gap = probe.gap;
    for (var i = 0; i < count; i++) {
      final index = items.indexAt(i);
      if (index == probe.source || !items.acceptsAt(i)) continue;
      final s0 = items.startAt(i, vertical: vertical);
      final e0 = items.endAt(i, vertical: vertical);
      final (start, end) = probe.reverse ? (-e0, -s0) : (s0, e0);
      final middle = (start + end) / 2;
      if (start <= proxyStart && proxyStart <= middle) return index;
      if (middle <= proxyEnd && proxyEnd <= end) return index + 1;
      if ((end <= proxyStart || (proxyEnd > end && proxyStart > middle)) &&
          gap < index + 1) {
        gap = index + 1;
      }
      if ((proxyEnd <= start || (proxyStart < start && proxyEnd < middle)) &&
          gap > index) {
        gap = index;
      }
    }
    return gap;
  }

  /// The item (other than [source]) whose middle half along [axis] holds
  /// [pointer], an item the drag would drop into; null when the pointer is
  /// between items' halves.
  ///
  /// Pinned items win over occluded scrolling rows.
  static int? itemUnderMiddle(
    MzDropItems items,
    Offset pointer,
    Axis axis,
    int source,
  ) {
    final vertical = axis == Axis.vertical;
    final at = vertical ? pointer.dy : pointer.dx;
    int? scrollingHit;
    for (var i = 0; i < items.length; i++) {
      final index = items.indexAt(i);
      if (index == source) continue;
      final start = items.startAt(i, vertical: vertical);
      final extent = items.endAt(i, vertical: vertical) - start;
      if (at < start + extent / 4 || at > start + extent * 3 / 4) continue;
      if (items.pinnedAt(i)) return index;
      scrollingHit ??= index;
    }
    return scrollingHit;
  }

  /// How many of the ascending [sorted] are below [value] (a binary
  /// search: O(log n), and O(1) reads per step on an [MzIndexRange]).
  static int countBelow(List<int> sorted, int value) =>
      mzLowerBound(sorted, value);

  /// Returns whether the ascending [sorted] holds [value].
  static bool sortedContains(List<int> sorted, int value) {
    final at = countBelow(sorted, value);
    return at < sorted.length && sorted[at] == value;
  }

  /// The nearest index from [value] on, stepping by [step] (-1 or 1),
  /// that the ascending, unique [sorted] does not hold: past the whole
  /// run of consecutive indices [value] is in, found by a binary search
  /// (a run's items are as far apart as their places).
  static int skipRun(List<int> sorted, int value, int step) {
    final p = countBelow(sorted, value);
    if (p == sorted.length || sorted[p] != value) return value;
    var (lo, hi) = step < 0 ? (0, p) : (p, sorted.length - 1);
    while (lo < hi) {
      final mid = step < 0 ? (lo + hi) >>> 1 : (lo + hi + 1) >>> 1;
      final inRun = (sorted[mid] - value).abs() == (mid - p).abs();
      if (step < 0) {
        inRun ? hi = mid : lo = mid + 1;
      } else {
        inRun ? lo = mid : hi = mid - 1;
      }
    }
    return sorted[lo] + step;
  }

  /// [MzReorderConfig.dragSetOf]'s answer [raw] for [index]: sorted, unique,
  /// within [count] items and holding [index].
  ///
  /// An [MzIndexRange] that holds [index] inside the list is taken as it is
  /// (O(1)).
  static List<int> dragSetFrom(List<int> raw, int index, int? count) {
    if (raw is MzIndexRange &&
        raw.contains(index) &&
        (count == null || raw.start + raw.length <= count)) {
      return raw;
    }
    final set = <int>{index};
    for (final i in raw) {
      if (i >= 0 && (count == null || i < count)) set.add(i);
    }
    return List<int>.unmodifiable(set.toList()..sort());
  }

  /// The drop of the items [indices] (picked at [from]) into the gap
  /// [gap] of a list of [itemCount] items with [index], or into [into]
  /// (then [gap] is the gap right after it).
  static MzReorderDrop drop({
    required int from,
    required List<int> indices,
    required int gap,
    required int? itemCount,
    required MzSliverIndex? index,
    int? into,
  }) {
    final n = itemCount ?? gap;
    final before = skipRun(indices, gap - 1, -1);
    final after = skipRun(indices, gap, 1);
    return MzReorderDrop(
      fromIndex: from,
      indices: indices,
      insertIndex: gap,
      toIndex: gap - countBelow(indices, gap),
      edge: into != null ? .onto : (gap > from ? .after : .before),
      intoIndex: into,
      beforeIndex: before >= 0 ? before : null,
      afterIndex: after < n ? after : null,
      sectionIndex: sectionOfGap(index, from, before),
    );
  }

  /// The index the picked item of [drop] has once [drop] is committed.
  ///
  /// [MzReorderDrop.toIndex] is where the first moved item lands; the
  /// moved items before the picked one land ahead of it.
  static int pickedDestination(MzReorderDrop drop) =>
      drop.toIndex + countBelow(drop.indices, drop.fromIndex);

  /// Returns whether the item at [i] of [index] is a header (pinned or
  /// unpinned).
  static bool isHeader(MzSliverIndex index, int i) =>
      index.isPinnedHeaderAt(i) || index.isLooseHeader(i);

  /// The section start whose section an item dropped after [before] lands in:
  /// [before] itself when it starts a section, the section a footer closes'
  /// parent, else [before]'s section.
  ///
  /// A dragged section start lands beside the sections of its own depth, so it
  /// gets the nearest shallower one. Null at top level.
  static int? sectionOfGap(MzSliverIndex? index, int from, int before) {
    if (index == null || before < 0 || before >= index.itemCount) return null;
    final (parents, depths) = (index.sectionParentAt, index.sectionDepthAt);
    var section = index.isPinnedFooterAt(before) || index.isLooseFooter(before)
        ? switch (parents(before)) {
            >= 0 && final o => parents(o),
            _ => -1,
          }
        : isHeader(index, before)
        ? before
        : parents(before);
    if (from >= 0 && from < index.itemCount && isHeader(index, from)) {
      final depth = depths(from);
      while (section >= 0 && depths(section) >= depth) {
        section = parents(section);
      }
    }
    return section >= 0 ? section : null;
  }

  static int? findSectionEndByDelegate(
    MzSliverChildDelegate data,
    int header,
    int n,
  ) {
    if (!data.tellsSections) return null;
    if (header + 1 >= n) return n;
    bool? inSec(int i) {
      var s = data.sectionOf(i);
      while (s != null && s > header) {
        final next = data.sectionOf(s);
        if (next == null) return false;
        if (next >= s) return null;
        s = next;
      }
      return s == header;
    }

    if (inSec(header + 1) case final first when first != true) {
      return first == null ? null : header + 1;
    }
    if (data.sectionEndOf(header + 1) case final f?
        when f > header &&
            f < n &&
            data.sectionOf(f) == header &&
            data.kindOf(f).isFooter) {
      return f + 1;
    }
    var (lo, step) = (header + 1, 1);
    for (; lo + step < n; lo += step, step <<= 1) {
      if (inSec(lo + step) case final p) {
        if (p == null) return null;
        if (!p) break;
      }
    }
    for (var hi = math.min(n, lo + step); lo + 1 < hi;) {
      final mid = (lo + hi) >>> 1;
      final p = inSec(mid);
      if (p == null) return null;
      p ? lo = mid : hi = mid;
    }
    return lo + 1;
  }

  static bool _boundary(MzSliverIndex index, int gap, int depth) {
    if (gap == index.itemCount) return true;
    if (isHeader(index, gap)) return index.sectionDepthAt(gap) <= depth;
    if (index.isPinnedFooterAt(gap)) return index.sectionDepthAt(gap) < depth;
    return index.isLooseFooter(gap) && index.kindAt(gap).level! < depth;
  }

  static int? _scanSegments(
    MzSliverIndex index,
    int lo,
    int hi,
    bool Function(int) hit, {
    required bool last,
  }) {
    final n = index.itemCount;
    int? found;
    for (
      var p = lo;
      p <= hi;
      p = index.isBoundary(p) ? p + 1 : index.segmentEndAfter(p)
    ) {
      if (p == n) return hit(n) ? n : found;
      if (index.isBoundary(p) && hit(p)) {
        if (!last) return p;
        found = p;
      }
    }
    return found;
  }

  static int? _scanBoundary(
    MzSliverIndex index,
    int from,
    int to,
    int depth,
    bool Function(int) accepts,
    MzSliverChildDelegate? data,
  ) {
    final n = index.itemCount;
    final fwd = from <= to;
    final step = fwd ? 1 : -1;
    if (!index.hasUnread) {
      bool hit(int g) => _boundary(index, g, depth) && accepts(g);
      if (!fwd && from == n && hit(n)) return n;
      final table = depth == 0
          ? index.sectionIndices
          : !index.hasLooseSections
          ? index.pinnedIndicesSorted
          : null;
      if (table != null) {
        final k0 = fwd
            ? mzLowerBound(table, from)
            : mzLowerBound(table, math.min(from, n - 1) + 1) - 1;
        for (var k = k0; fwd ? k < table.length : k >= 0; k += step) {
          final g = table[k];
          if (fwd ? g > to : g < to) break;
          if (hit(g)) return g;
        }
        return fwd && to == n && hit(n) ? n : null;
      }
      if (fwd) return _scanSegments(index, from, to, hit, last: false);
      var hi = math.min(from, n - 1);
      final secs = index.sectionIndices;
      for (var k = mzLowerBound(secs, hi + 1) - 1; hi >= to; k--) {
        final sec = k >= 0 ? secs[k] : -1;
        if (_scanSegments(index, math.max(to, sec + 1), hi, hit, last: true)
            case final h?) {
          return h;
        }
        if (sec >= to && hit(sec)) return sec;
        hi = sec - 1;
      }
      return null;
    }
    if (data == null) return null;
    for (var g = from; fwd ? g <= to : g >= to;) {
      if (g == n) {
        if (accepts(n)) return n;
        g += step;
        continue;
      }
      final k = data.kindOf(g);
      if ((k.isHeader ? k.level! <= depth : k.isFooter && k.level! < depth) &&
          accepts(g)) {
        return g;
      }
      var s = data.sectionOf(g);
      if (!fwd) {
        final sk = s != null && s >= 0 && s < g ? data.kindOf(s) : null;
        g = sk != null && sk.isHeader && sk.level! >= depth ? s! : g - 1;
      } else {
        var skip = k.isHeader && k.level! >= depth ? g : -1;
        while (s != null && s >= 0) {
          final sk = data.kindOf(s);
          if (!sk.isHeader || sk.level! < depth) break;
          skip = s;
          final p = data.sectionOf(s);
          if (p == null || p >= s) break;
          s = p;
        }
        final end = skip >= 0 ? findSectionEndByDelegate(data, skip, n) : null;
        g = end != null && end > g ? end : g + 1;
      }
    }
    return null;
  }

  /// Where the moves of the section headed by [header] go, as
  /// [MzSliverState.moveSection]'s `to`: before the previous section boundary,
  /// after the next section, to the first or the last boundary.
  ///
  /// Boundaries are where a section a header drags lands; [accepts] filters the
  /// moves, given as [MzSliverState.moveSection]'s `to` and the section's item
  /// count. Null entries have no target; null when [header] is no header.
  static ({int? up, int? start, int? down, int? end})? sectionMoveTargets(
    MzSliverIndex index,
    int header, {
    int? knownEnd,
    bool Function(int to, int count)? accepts,
    MzSliverChildDelegate? delegate,
  }) {
    if (header < 0 || header >= index.itemCount || !isHeader(index, header)) {
      return null;
    }
    final end = knownEnd ?? index.sectionEndOf(header);
    final count = end - header;
    final n = index.itemCount;
    final depth = index.sectionDepthAt(header);
    bool target(int gap) =>
        accepts?.call(gap < header ? gap : gap - count, count) ?? true;
    int? scan(int from, int to) =>
        _scanBoundary(index, from, to, depth, target, delegate);
    final up = header > 0 ? scan(header - 1, 0) : null;
    final down = end < n ? scan(end + 1, n) : null;
    final last = down == null ? null : scan(n, end + 1);
    return (
      up: up,
      start: up == null ? null : scan(0, up),
      down: down == null ? null : down - count,
      end: last == null ? null : last - count,
    );
  }

  /// Where a dragged item at [from] may open its gap near [insert].
  ///
  /// A dragged section ([sectionEnd] its end) does not move inside itself
  /// or right after itself. With [strict] (a section move, or a header
  /// moved alone with no `canDropTo`) a header lands only at a section
  /// boundary: a gap between a header and its first row would empty that
  /// section and take its rows, so it moves forward to the next boundary.
  /// Null when there is none.
  static int? sectionBoundaryGap(
    MzSliverIndex? index,
    int from,
    int insert, {
    required int? sectionEnd,
    required bool strict,
    MzSliverChildDelegate? delegate,
  }) {
    if (sectionEnd != null && insert > from && insert <= sectionEnd) {
      return from;
    }
    if (insert == from || insert == from + 1) return insert;
    if (!strict ||
        index == null ||
        from >= index.itemCount ||
        !isHeader(index, from)) {
      return insert;
    }
    return _scanBoundary(
      index,
      insert,
      insert < from ? from : index.itemCount,
      index.sectionDepthAt(from),
      (_) => true,
      delegate,
    );
  }
}
