/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_slivers/src/render/render_mz_sliver.dart';
library;

import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
import 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
import 'package:mz_slivers/src/debug.dart';

// ============================================================================
// MzSliverIndex — pre-computed item index
// ============================================================================

/// The index of the items of an `MzSliver`: their kinds, pin parents, sections
/// and declared extents, as the list read them from its delegate
/// ([MzSliverChildDelegate.kindOf], [MzSliverChildDelegate.extentOf]).
///
/// The list's own, not exported, or the one the delegate's
/// [MzSliverChildDelegate.itemRuns] hold. Without runs it reads every item once
/// when the structure is new ([MzSliverChildDelegate.structureChanged]), so the
/// kind and the declared extent of an item count before it shows, and never as
/// the list scrolls.
///
/// An index is immutable. Read it through [itemCount], [kindAt],
/// [sectionOf], [pinParentOf] and [declaredExtentAt].
///
/// ## Storage
///
/// The index keeps no per-item tables. Items are stored as *segments*: a
/// header, footer or section start is a segment of its own, and each run of
/// plain items between two of them that shares one pin parent and one
/// section is one segment. Declared extents are stored as runs of equal
/// values. A read of one item finds its segment and run, in O(1) when the
/// items are read in order (the index remembers the last ones found) and
/// in O(log segments) otherwise.
///
/// Items that measure although their run declares an extent
/// ([MzSliverChildDelegate.measuredItems]) are kept beside the tables
/// ([measuring]), so that one more or one fewer of them costs their number, not
/// the items.
@internal
@immutable
class MzSliverIndex {
  MzSliverIndex._(_IndexCompiler c, _Tables t, _Starts pins, _Starts all)
    : itemCount = c._writer._rows,
      _segStart = t.segStart,
      _segFlags = t.segFlags,
      _segDepth = t.segDepth,
      _segParent = t.segParent,
      _segSection = t.segSection,
      _segSectionDepth = t.segSectionDepth,
      _runStart = t.runStart,
      _runExtent = t.runExtent,
      _sums = _ExtentSums(c._writer._rows, t),
      _measuring = _MeasuringItems.none,
      pinnedIndicesSorted = c.pinnedIndicesSorted,
      headerIndices = pins.at,
      headerBoundaries = pins.next,
      anchorOfFooter = c.anchorOfFooter,
      footersByDepth = c.footersByDepth,
      topLevelFooters = c.topLevelFooters,
      _closes = c._closes,
      sortedFooterDepths = c.footersByDepth != null
          ? (c.footersByDepth!.keys.toList()..sort())
          : const <int>[],
      maxPinDepth = c.maxDepth,
      maxHeaderDeclared = c.maxHeaderDeclared,
      hasLooseSections = c._loose,
      sectionIndices = all.at,
      sectionBoundaries = all.next;

  // The items of [of], [_measuring] of them measured.
  MzSliverIndex._measuring(MzSliverIndex of, this._measuring)
    : itemCount = of.itemCount,
      _segStart = of._segStart,
      _segFlags = of._segFlags,
      _segDepth = of._segDepth,
      _segParent = of._segParent,
      _segSection = of._segSection,
      _segSectionDepth = of._segSectionDepth,
      _runStart = of._runStart,
      _runExtent = of._runExtent,
      _sums = of._sums,
      pinnedIndicesSorted = of.pinnedIndicesSorted,
      headerIndices = of.headerIndices,
      headerBoundaries = of.headerBoundaries,
      anchorOfFooter = of.anchorOfFooter,
      footersByDepth = of.footersByDepth,
      topLevelFooters = of.topLevelFooters,
      _closes = of._closes,
      sortedFooterDepths = of.sortedFooterDepths,
      maxPinDepth = of.maxPinDepth,
      maxHeaderDeclared = of.maxHeaderDeclared,
      hasLooseSections = of.hasLooseSections,
      sectionIndices = of.sectionIndices,
      sectionBoundaries = of.sectionBoundaries;

  /// Creates the [MzSliverIndex] of the items of [delegate].
  ///
  /// Its [MzSliverChildDelegate.itemRuns] are the index as they stand. Uniform
  /// items ([MzSliverChildDelegate.uniformItems]) build in `O(1)` with
  /// one run of [MzSliverChildDelegate.itemExtent]; otherwise every item's kind
  /// and declared extent is read, without building widgets.
  factory MzSliverIndex.of(MzSliverChildDelegate delegate) =>
      (delegate.itemRuns?.index ?? MzSliverIndex._read(delegate)).measuring(
        delegate.measuredItems,
      );

  factory MzSliverIndex._read(MzSliverChildDelegate delegate) {
    final count = delegate.childCount;
    if (delegate.uniformItems) {
      final extent = _validExtent(0, delegate.itemExtent);
      return (_IndexCompiler()..place(0, count, MzSliverItemKind.item, extent))
          .finish();
    }
    if (mzSliverCounters case final counters?) counters.indexItemsRead += count;
    final itemExtent = delegate.itemExtent;
    final compiler = _IndexCompiler();
    final rows = MzRowReader(delegate);
    for (var i = 0; i < count; i++) {
      final kind = rows.kindOf(i);
      final extent = itemExtent == null
          ? rows.extentOf(i)
          // With an item extent, headers and footers measure.
          : (kind.isItem ? _validExtent(i, itemExtent) : double.nan);
      compiler.place(i, 1, kind, extent);
    }
    rows.report();
    return compiler.finish();
  }

  /// Total number of items this index describes.
  final int itemCount;

  // ---- Segment and extent tables ------------------------------------------
  //
  // Segment k holds items `[_segStart[k], _segStart[k + 1])` (the last one
  // up to [itemCount]), which share its pin flags, depths, pin parent and
  // section. Extent run k holds items `[_runStart[k], _runStart[k + 1])`,
  // which share one declared extent. Shared by reference between an index
  // and the indexes derived from it, so nothing may write to them.

  final Int32List _segStart;
  final Uint8List _segFlags;
  final Int16List _segDepth;
  final Int32List _segParent;
  final Int32List _segSection;
  final Int16List _segSectionDepth;
  final Int32List _runStart;
  final Float64List _runExtent;

  final _ExtentSums _sums;

  // The items that measure although their run declares an extent.
  final _MeasuringItems _measuring;

  /// These items, those of [items] that declare an extent measured
  /// instead; this same index when they already are.
  ///
  /// O([items]).
  MzSliverIndex measuring(Iterable<int> items) {
    final at = {
      for (final i in items)
        if (i >= 0 && i < itemCount && !runExtentAt(i).isNaN) i,
    }.toList()..sort();
    if (listEquals(at, _measuring.starts)) return this;
    final kinds = [for (final i in at) estimateKindAt(i)];
    return MzSliverIndex._measuring(
      this,
      _MeasuringItems.ones(at, kinds, [for (final i in at) runExtentAt(i)]),
    );
  }

  // The segment (at 0) and extent run (at 1) last found: reads in item
  // order find the next one without a search. Not part of the index's
  // value.
  final Int32List _cursor = Int32List(2);

  // The segment holding item [index]: O(1) at or a few after the last
  // one found (reads in item order, such as each section start in turn),
  // else a binary search.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  int _segmentOf(int index) => _seek(_segStart, 0, index);

  // The extent run holding item [index], as [_segmentOf].
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  int _runOf(int index) => _seek(_runStart, 1, index);

  // The place in [starts] holding [index], from cursor [which].
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  int _seek(Int32List starts, int which, int index) {
    if (index < 0 || index >= itemCount) {
      RangeError.checkValueInInterval(index, 0, itemCount - 1, 'index');
    }
    if (starts.length == itemCount) return index;
    final cursor = _cursor;
    var k = cursor[which];
    if (starts[k] <= index) {
      final n = starts.length;
      for (final stop = k + 4; k < stop; k++) {
        if (k + 1 == n || index < starts[k + 1]) return cursor[which] = k;
      }
    }
    return cursor[which] = mzLowerBound(starts, index + 1) - 1;
  }

  /// The pin kind of item [index]: [mzPinHeaderFlag] for a pinned header,
  /// [mzPinFooterFlag] for a pinned footer, `0` for an item or non-pinning
  /// boundary ([isLooseHeader] / [isLooseFooter] tell them apart).
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  int flagsAt(int index) => _segFlags[_segmentOf(index)];

  /// Returns whether item [index] is a pinned header.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  bool isPinnedHeaderAt(int index) => flagsAt(index) & mzPinHeaderFlag != 0;

  /// Returns whether item [index] is a pinned footer.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  bool isPinnedFooterAt(int index) => flagsAt(index) & mzPinFooterFlag != 0;

  /// The effective pin depth of item [index]: -1 for items, 0 for top-level
  /// pinned items, `parent.depth + 1` for nested pinned items.
  int depthAt(int index) {
    final k = _segmentOf(index);
    return _segFlags[k] == 0 ? -1 : _segDepth[k];
  }

  /// The pin parent of item [index] (see [pinParentOf]), or -1.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  int pinParentAt(int index) => _segParent[_segmentOf(index)];

  /// The section start item [index] lives under, pinned or not (for a footer,
  /// the one it closes), or -1.
  ///
  /// [pinParentAt] when [hasLooseSections] is false.
  int sectionParentAt(int index) => _segSection[_segmentOf(index)];

  /// The nesting depth of item [index] counting every enclosing section start,
  /// pinned or not: 0 for a top-level section start, -1 for items, and for a
  /// footer that does not pin, [_kLooseFooter].
  ///
  /// [depthAt] when [hasLooseSections] is false.
  int sectionDepthAt(int index) => _segSectionDepth[_segmentOf(index)];

  /// The declared extent of item [index] ([MzSliverChildDelegate.extentOf]),
  /// NaN when it self-sizes ([MzSliverChildDelegate.measuredItems] do).
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  double declaredAt(int index) =>
      _measuring.starts.isNotEmpty && _measuring.holds(index)
      ? double.nan
      : runExtentAt(index);

  /// The extent the run of item [index] declares, NaN for none, whether or not
  /// the item measures all the same.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  double runExtentAt(int index) => _runExtent[_runOf(index)];

  /// The sum of the declared extents of the items before [index], in
  /// O(log extent runs); the items that measure add none.
  double declaredBefore(int index) {
    if (index <= 0) return 0;
    final r = _runOf(index - 1);
    final extent = _runExtent[r];
    return _sums.declared[r] +
        (extent.isNaN ? 0 : (index - _runStart[r]) * extent) -
        _measuring.declaredBefore(index);
  }

  /// How many of the items before [index] declare no extent and are of estimate
  /// [kind] ([estimateKindAt]), in O(log segments).
  int measuringBefore(int index, int kind) =>
      _sums.measuring.before(index, kind) + _measuring.before(index, kind);

  /// The extent of the items before [index]: the declared ones, and
  /// [estimates] by kind of the others.
  double extentBefore(int index, List<double> estimates) {
    var sum = declaredBefore(index);
    if (_sums.measuring.starts.isEmpty && _measuring.starts.isEmpty) return sum;
    for (var kind = 0; kind < mzEstimateKinds; kind++) {
      final count = measuringBefore(index, kind);
      if (count != 0) sum += count * estimates[kind];
    }
    return sum;
  }

  /// The largest extent declared for a pinned header, 0 for none.
  final double maxHeaderDeclared;

  /// Which estimate item [index] takes before it is measured: that of an item
  /// ([mzEstimateItem]), a pinned header, a pinned footer, or a header or
  /// footer that scrolls.
  int estimateKindAt(int index) {
    final k = _segmentOf(index);
    return _estimateKind(_segFlags[k], _segSectionDepth[k]);
  }

  /// The first item after [index] that is a header, a footer or a section
  /// start, or [itemCount]: the items between share [index]'s segment.
  int segmentEndAfter(int index) {
    final k = _segmentOf(index);
    return k + 1 < _segStart.length ? _segStart[k + 1] : itemCount;
  }

  /// The first item from which on every item declares one same extent, or none
  /// declares any.
  int get uniformFrom => math.max(
    _runStart.isEmpty ? 0 : _runStart.last,
    _measuring.starts.isEmpty ? 0 : _measuring.starts.last + 1,
  );

  /// How many leading items have the kind and the section they have in
  /// [other].
  ///
  /// O(segments).
  int sameKindsBefore(MzSliverIndex other) {
    if (identical(this, other)) return itemCount;
    for (var k = 0; ; k++) {
      final start = k < _segStart.length ? _segStart[k] : itemCount;
      final otherStart = k < other._segStart.length
          ? other._segStart[k]
          : other.itemCount;
      if (start != otherStart ||
          start == itemCount ||
          start == other.itemCount ||
          _segFlags[k] != other._segFlags[k] ||
          _segSection[k] != other._segSection[k] ||
          _segSectionDepth[k] != other._segSectionDepth[k]) {
        return math.min(start, otherStart);
      }
    }
  }

  /// The first item after [index] in another segment or extent run: the
  /// items between share [index]'s kind, section and declared extent.
  int stretchEndAfter(int index) {
    final r = _runOf(index);
    final end = r + 1 < _runStart.length ? _runStart[r + 1] : itemCount;
    return math.min(_measuring.changeAfter(index, end), segmentEndAfter(index));
  }

  /// The first item from [start] with no pin flags ([flagsAt] zero: an item, or
  /// a header or footer that does not pin) and no declared extent, or -1.
  ///
  /// O(log segments).
  int firstUndeclaredUnpinned([int start = 0]) {
    final a = _sums.measuring.firstUnpinned(start);
    final b = _measuring.firstUnpinned(start);
    return a < 0 || (b >= 0 && b < a) ? b : a;
  }

  /// Sorted list of pinned (header + footer) item indices.
  final List<int> pinnedIndicesSorted;

  /// Header item indices in item order.
  final List<int> headerIndices;

  /// For each header, by its place in [headerIndices], the item index of the
  /// next section-boundary header (the next header at effective depth ≤ its
  /// own), or `-1`.
  ///
  /// Read it by item through [nextHeaderBoundaryOf].
  ///
  /// One entry per header, not per item: an edit copies it in O(headers).
  final Int32List headerBoundaries;

  /// Sparse footer-index → anchor-item-index map.
  ///
  /// Null when no footers.
  final Map<int, int>? anchorOfFooter;

  /// Footer indices grouped by effective depth, in item order.
  ///
  /// Null when no footers.
  final Map<int, List<int>>? footersByDepth;

  /// Top-level (unanchored) footer indices in item order (always depth 0).
  ///
  /// Null when none exist.
  final List<int>? topLevelFooters;

  /// Footer depths in ascending order.
  ///
  /// Empty when no footers.
  final List<int> sortedFooterDepths;

  /// Maximum effective depth seen across all pinned items; `-1` for
  /// lists with no pinned items.
  final int maxPinDepth;

  /// Whether the list contains at least one pinned header.
  bool get hasHeaders => headerIndices.isNotEmpty;

  /// Whether the list contains at least one pinned footer.
  bool get hasFooters => footersByDepth != null;

  // ---- Section tables ---------------------------------------------------
  //
  // Every section start, pinned or not, and every footer, pinned or not.
  // A list whose section starts all pin (and whose footers all pin) has
  // the same sections as pins, and [flagsAt] tells which items pin.

  /// Whether the list contains at least one header that does not pin
  /// (non-pinning section start), or a footer that does not pin, or a
  /// group level the pin depths do not show: the section tables then
  /// differ from the pin tables.
  final bool hasLooseSections;

  /// Item indices of every section start, pinned or not
  /// (`MzSliverItemKind.header(pinned: false)`), in item order: those of
  /// [headerIndices] when [hasLooseSections] is `false`.
  final List<int> sectionIndices;

  /// The items that start a section (a header, pinned or not), in item order:
  /// the groups of the list.
  List<int> get sectionStarts => UnmodifiableListView(sectionIndices);

  /// For each section start, by its place in [sectionIndices], the item index
  /// of the next section start at the same section depth or shallower, or `-1`.
  ///
  /// Read it by item through [nextSectionBoundaryOf].
  final Int32List sectionBoundaries;

  // ---- Read access ----------------------------------------------------------

  /// The [MzSliverItemKind] of item [index]: its role and group level.
  ///
  /// Items read as [MzSliverItemKind.item] (the index keeps no item
  /// levels), with no allocation; a header or footer is made from the
  /// index's flags. Per-row hot paths read the flags themselves
  /// ([flagsAt], [isBoundary]).
  MzSliverItemKind kindAt(int index) {
    final k = _segmentOf(index);
    final pinned = _segFlags[k] != 0;
    final depth = _segSectionDepth[k];
    final loose = depth == _kLooseFooter;
    if (loose || _segFlags[k] & mzPinFooterFlag != 0) {
      return MzSliverItemKind.footer(
        level: loose ? _segDepth[k] : depth,
        pinned: pinned,
        closes: _closes[index],
      );
    }
    if (depth < 0) return MzSliverItemKind.item;
    return MzSliverItemKind.header(
      level: depth,
      pinned: pinned,
      closes: _closes[index],
    );
  }

  // [MzSliverItemKind.closes] of the headers and footers that have it.
  final Map<int, int> _closes;

  /// Returns whether item [index] starts a section that does not pin
  /// (`MzSliverItemKind.header(pinned: false)`).
  bool isLooseHeader(int index) {
    final k = _segmentOf(index);
    return _segFlags[k] == 0 && _segSectionDepth[k] >= 0;
  }

  /// Returns whether item [index] is a footer that does not pin
  /// (`MzSliverItemKind.footer(pinned: false)`): a row that scrolls but closes
  /// its group, for section spacing and decorations.
  ///
  /// The pin tables never hold it.
  bool isLooseFooter(int index) {
    final k = _segmentOf(index);
    return _segFlags[k] == 0 && _segSectionDepth[k] == _kLooseFooter;
  }

  /// Returns whether item [index] is a header, a footer or a section start,
  /// pinned or not: anything but a plain item.
  bool isBoundary(int index) {
    final k = _segmentOf(index);
    return _segFlags[k] != 0 || _segSectionDepth[k] != -1;
  }

  /// The section that goes on after item [index], or -1: a header's own, and
  /// after a footer the one around that it closes.
  int sectionAfter(int index) => index < 0
      ? -1
      : sectionDepthAt(index) >= 0
      ? index
      : isBoundary(index)
      ? sectionParentAt(sectionParentAt(index))
      : sectionParentAt(index);

  // The section around item [index]; none is after the last item.
  int _sectionOn(int index) => index < itemCount ? sectionParentAt(index) : -1;

  /// The section that the item at [from] is in once it moved to [to], or -1.
  ///
  /// Where sections end there, it stays in its own if that is one of them or
  /// goes on, else it is in the innermost.
  int sectionOfMoved(int from, int to) {
    final above = sectionAfter(mzItemAtPlace(to - 1, from, to));
    final below = _sectionOn(mzItemAtPlace(to + 1, from, to));
    final own = sectionParentAt(from);
    var section = above;
    while (section != own && section != below && section >= 0) {
      section = sectionParentAt(section);
    }
    return section == own ? own : above;
  }

  /// Whether a section ends before [place] once the item at [from] moved to
  /// [to].
  ///
  /// The items of a header that goes away are in the section above it.
  bool endsSectionBefore(int place, int from, int to) {
    final above = place - 1 == to
        ? sectionOfMoved(from, to)
        : sectionAfter(mzItemAtPlace(place - 1, from, to));
    final below = place == to
        ? sectionOfMoved(from, to)
        : _sectionOn(mzItemAtPlace(place, from, to));
    return place > 0 && above != below && below != from;
  }

  /// The index of the section start (a header, pinned or not) that item
  /// [index] lives under, or null for a top-level item.
  ///
  /// For a footer, the section it closes.
  int? sectionOf(int index) => switch (sectionParentAt(index)) {
    < 0 => null,
    final s => s,
  };

  /// The index of the header [index] pins under: its enclosing header,
  /// skipping headers that do not pin, or null when it has none.
  ///
  /// For a footer, the header it closes.
  int? pinParentOf(int index) => switch (pinParentAt(index)) {
    < 0 => null,
    final p => p,
  };

  /// The next section-boundary header after header [header] (the next header at
  /// its effective depth or shallower), or `-1` when none or when [header] is
  /// not a header.
  ///
  /// O(log headers).
  int nextHeaderBoundaryOf(int header) {
    final k = _placeOf(headerIndices, header);
    return k < 0 ? -1 : headerBoundaries[k];
  }

  /// The next section start after section start [start] at its section depth or
  /// shallower, or `-1` when none or when [start] starts no section.
  ///
  /// O(log sections).
  int nextSectionBoundaryOf(int start) {
    final k = sectionPlaceOf(start);
    return k < 0 ? -1 : sectionBoundaries[k];
  }

  /// The place of section start [start] in [sectionIndices], or `-1` when
  /// [start] starts no section.
  ///
  /// O(log sections).
  int sectionPlaceOf(int start) => _placeOf(sectionIndices, start);

  /// One past the last item of the section started at [start]: at most its next
  /// section boundary (the next section start at its depth or shallower, else
  /// [itemCount]).
  ///
  /// Trailing items before the boundary that belong to an enclosing section or
  /// to top level (after a footer or an `itemAt` row closed the group) are
  /// excluded, so a section ends at its last item.
  ///
  /// O(log segments + trailing outer segments).
  int sectionEndOf(int start) {
    final place = sectionPlaceOf(start);
    if (place < 0) return math.min(start + 1, itemCount);
    final boundary = sectionBoundaries[place];
    var end = boundary < 0 ? itemCount : boundary;
    var probe = end - 1;
    while (probe > start) {
      final k = _segmentOf(probe);
      var parent = _segSection[k];
      while (parent > start) {
        parent = _segSection[_segmentOf(parent)];
      }
      if (parent == start) break;
      end = math.max(start + 1, _segStart[k]);
      probe = end - 1;
    }
    return end;
  }

  static int _placeOf(List<int> starts, int item) {
    final k = mzLowerBound(starts, item);
    return k < starts.length && starts[k] == item ? k : -1;
  }

  /// The declared extent ([MzSliverChildDelegate.extentOf]) of item [index], or
  /// null when the item self-sizes.
  double? declaredExtentAt(int index) => switch (declaredAt(index)) {
    final e when e.isNaN => null,
    final e => e,
  };

  @override
  String toString() {
    final headers = headerIndices.length;
    final footers = pinnedIndicesSorted.length - headers;
    final sections = sectionIndices.length - headers;
    return '${describeIdentity(this)}(itemCount: $itemCount, '
        'headers: $headers, footers: $footers, loose sections: $sections)';
  }
}

// The starts of sections, in item order, and for each the next one at its
// depth or shallower, or -1.
typedef _Starts = ({List<int> at, Int32List next});

// The section [starts] at [depths] (by place in [starts]). With a monotonic
// stack of places.
_Starts _startsAt(List<int> starts, List<int> depths) {
  final next = Int32List(starts.length);
  final stack = <int>[];
  for (var k = 0; k < starts.length; k++) {
    final dh = depths[k];
    while (stack.isNotEmpty && depths[stack.last] >= dh) {
      next[stack.removeLast()] = starts[k];
    }
    next[k] = -1;
    stack.add(k);
  }
  return (at: starts, next: next);
}

/// The item at [place] once the item at [from] moved to [to].
@internal
int mzItemAtPlace(int place, int from, int to) => place == to
    ? from
    : place >= from && place < to
    ? place + 1
    : place > to && place <= from
    ? place - 1
    : place;

/// The first index in `[start, end)` of [sorted] whose entry is `>= target`.
@internal
int mzLowerBound(List<int> sorted, int target, [int start = 0, int? end]) {
  var lo = start;
  var hi = end ?? sorted.length;
  while (lo < hi) {
    final mid = (lo + hi) >>> 1;
    sorted[mid] < target ? lo = mid + 1 : hi = mid;
  }
  return lo;
}

/// Asks an app's callbacks for the kinds and declared extents of the rows of
/// [_delegate], in a pass over any of them.
///
/// A callback that throws costs the list that row's answer, as an item builder
/// that throws costs a [SliverChildBuilderDelegate] that row: the list reads
/// its rows as the element tree updates, where an error would take the list
/// out of it. One that fails for a row may fail for every row, so a pass
/// reports the first error of each callback, and how many there were
/// ([report]).
@internal
final class MzRowReader {
  /// Creates a reader of the rows of [_delegate].
  MzRowReader(this._delegate);

  final MzSliverChildDelegate _delegate;
  final _kindErrors = _RowErrors('kind');
  final _extentErrors = _RowErrors('extent');

  /// The kind of item [index]; an item's where that is an error.
  MzSliverItemKind kindOf(int index) {
    try {
      return _delegate.kindOf(index);
    } on Object catch (exception, stack) {
      _kindErrors.add(exception, stack, index);
      return MzSliverItemKind.item;
    }
  }

  /// The extent item [index] declares, NaN for one that measures itself: it
  /// declares none, or the answer is an error or no extent.
  double extentOf(int index) {
    try {
      return _validExtent(index, _delegate.extentOf(index));
    } on Object catch (exception, stack) {
      _extentErrors.add(exception, stack, index);
      return double.nan;
    }
  }

  /// Ends the pass: reports its errors.
  void report() {
    _kindErrors.report();
    _extentErrors.report();
  }
}

// The errors of the callback that tells what rows are [_of], in one pass.
class _RowErrors {
  _RowErrors(this._of);

  final String _of;
  ({Object exception, StackTrace stack, int index})? _first;
  int _count = 0;

  void add(Object exception, StackTrace stack, int index) {
    _first ??= (exception: exception, stack: stack, index: index);
    _count++;
  }

  void report() {
    final first = _first;
    if (first == null) return;
    final rows = _count == 1 ? 'the row' : '$_count rows, the first';
    _first = null;
    _count = 0;
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: first.exception,
        stack: first.stack,
        library: 'mz_slivers',
        context: ErrorDescription(
          'reading the $_of of $rows at index ${first.index}',
        ),
      ),
    );
  }
}

// Validates a declared extent from a delegate; returns `double.nan` to
// self-measure when null or invalid in release mode.
double _validExtent(int index, double? value) {
  if (value == null) return double.nan;
  assert(
    value >= 0 && value.isFinite,
    'extentOf($index) returned $value; must be null, finite, and >= 0',
  );
  return value >= 0 && value.isFinite ? value : double.nan;
}

/// Adds [count] items of one [kind] and declared [extent] (`null` to measure
/// each) to the [MzSliverItemRuns] being built.
typedef MzItemRunAdder = void Function(
  int count, {
  MzSliverItemKind kind,
  double? extent,
});

/// The items of an `MzSliver` as runs: how many items in a row share one kind
/// and one declared extent.
///
/// Whoever knows the sections of a list says so here instead of being asked
/// for each item ([MzSliverChildDelegate.kindOf],
/// [MzSliverChildDelegate.extentOf]): a list of a million rows in ten groups
/// is some twenty runs, and new data then costs the list its runs, not its
/// rows. The kinds and extents of the items follow from the runs ([kindAt],
/// [extentAt]).
///
/// ```dart
/// final runs = MzSliverItemRuns.build((add) {
///   for (final group in groups) {
///     add(1, kind: const MzSliverItemKind.header(level: 0), extent: 40);
///     add(group.length, extent: 32);
///   }
/// });
/// ```
///
/// Immutable: build it as the data changes and keep it with the data, not in
/// `build`. Another object is a new structure to the list
/// ([MzSliverChildDelegate.structureChanged]).
@immutable
class MzSliverItemRuns {
  /// Creates the [MzSliverItemRuns] that [build] adds in item order.
  factory MzSliverItemRuns.build(void Function(MzItemRunAdder add) build) {
    final compiler = _IndexCompiler();
    build((count, {kind = MzSliverItemKind.item, extent}) {
      assert(count >= 0, 'a run has a count >= 0');
      final from = compiler._writer._rows;
      final declared = _validExtent(from, extent);
      if (kind.isItem) {
        compiler.place(from, count, kind, declared);
        return;
      }
      for (var i = from; i < from + count; i++) {
        compiler.place(i, 1, kind, declared);
      }
    });
    return MzSliverItemRuns._(compiler.finish());
  }

  const MzSliverItemRuns._(this.index);

  /// The list's index of these items.
  @internal
  final MzSliverIndex index;

  /// The number of items.
  int get itemCount => index.itemCount;

  /// The kind of the item at [index]; the runs keep no level of a plain item
  /// ([MzSliverItemKind.itemAt]).
  MzSliverItemKind kindAt(int index) => this.index.kindAt(index);

  /// The declared extent of the item at [index], or `null` when it measures.
  double? extentAt(int index) => this.index.declaredExtentAt(index);

  @override
  String toString() => '${describeIdentity(this)}(itemCount: $itemCount)';
}

/// Pin-flag bit for a pinned header in [MzSliverIndex.flagsAt].
@internal
const int mzPinHeaderFlag = 1;

/// Pin-flag bit for a pinned footer in [MzSliverIndex.flagsAt].
@internal
const int mzPinFooterFlag = 2;

// The largest group level ([MzSliverItemKind]).
const int _kMaxLevel = 32767;

// The section depth of a footer that does not pin
// (`MzSliverItemKind.footer(pinned: false)`): it starts no section, and its
// section parent is the group it closes.
const int _kLooseFooter = -2;

/// The estimate kind of a plain item ([MzSliverIndex.estimateKindAt]).
@internal
const int mzEstimateItem = 0;

/// The estimate kind of a pinned header.
@internal
const int mzEstimateHeader = 1;

/// The estimate kind of a pinned footer.
@internal
const int mzEstimateFooter = 2;

/// The estimate kind of a header or footer that scrolls.
@internal
const int mzEstimateLoose = 3;

/// The number of estimate kinds.
@internal
const int mzEstimateKinds = 4;

int _estimateKind(int flags, int sectionDepth) => switch (flags) {
  mzPinHeaderFlag => mzEstimateHeader,
  mzPinFooterFlag => mzEstimateFooter,
  _ => sectionDepth == -1 ? mzEstimateItem : mzEstimateLoose,
};

// Stretches of items that measure, each of one estimate kind, and how many
// of each kind lie before them.
final class _MeasuringItems {
  _MeasuringItems(this.starts, this._kinds, this._counts, [this._declared]);

  // Single items [at], ascending, of [kinds], whose runs declare [extents].
  factory _MeasuringItems.ones(
    List<int> at,
    List<int> kinds,
    List<double> extents,
  ) {
    final sums = Float64List(at.length + 1);
    final counts = Int32List((at.length + 1) * mzEstimateKinds);
    for (var k = 0; k < at.length; k++) {
      sums[k + 1] = sums[k] + extents[k];
      _addTo(counts, k, kinds[k], 1);
    }
    return _MeasuringItems(at, kinds, counts, sums);
  }

  static final none = _MeasuringItems.ones(const [], const [], const []);

  final List<int> starts;
  final List<int> _kinds;

  // Per stretch and after the last, [mzEstimateKinds] numbers: the items of
  // each kind before it.
  final Int32List _counts;

  // Per stretch and after the last, what the runs of the items before it
  // declare.
  final Float64List? _declared;

  // The stretch last found.
  int _cursor = 0;

  // Writes the counts after stretch [k], [count] items of [kind].
  static void _addTo(Int32List counts, int k, int kind, int count) {
    final at = k * mzEstimateKinds;
    for (var j = 0; j < mzEstimateKinds; j++) {
      counts[at + mzEstimateKinds + j] =
          counts[at + j] + (j == kind ? count : 0);
    }
  }

  // The first stretch that starts at [index] or later.
  int _from(int index) {
    final k = _cursor;
    if ((k == 0 || starts[k - 1] < index) &&
        (k == starts.length || starts[k] >= index)) {
      return k;
    }
    return _cursor = mzLowerBound(starts, index);
  }

  bool holds(int index) {
    final k = _from(index);
    return k < starts.length && starts[k] == index;
  }

  // The number of items of [kind] before [index].
  int before(int index, int kind) {
    final k = _from(index);
    if (k == 0) return 0;
    final count = _counts[k * mzEstimateKinds + kind];
    if (_kinds[k - 1] != kind) return count;
    final past = _counts[(k - 1) * mzEstimateKinds + kind];
    return past + math.min(count - past, index - starts[k - 1]);
  }

  double declaredBefore(int index) => _declared?[_from(index)] ?? 0;

  // The first item after [index], up to [end], that measures when [index]
  // does not, or the other way round.
  int changeAfter(int index, int end) {
    if (starts.isEmpty) return end;
    final k = _from(index);
    if (k < starts.length && starts[k] == index) return index + 1;
    return k < starts.length ? math.min(end, starts[k]) : end;
  }

  // The first item from [start] of a kind that does not pin, or -1.
  int firstUnpinned(int start) {
    int unpinned(int k) =>
        _counts[k * mzEstimateKinds + mzEstimateItem] +
        _counts[k * mzEstimateKinds + mzEstimateLoose];
    final past = before(start, mzEstimateItem) + before(start, mzEstimateLoose);
    if (past == unpinned(starts.length)) return -1;
    var lo = 0;
    var hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      unpinned(mid + 1) > past ? hi = mid : lo = mid + 1;
    }
    return math.max(start, starts[lo]);
  }
}

// What the declared extents before a run sum to, and the items that declare
// none, as an index is first asked.
final class _ExtentSums {
  _ExtentSums(this._itemCount, this._t);

  final int _itemCount;
  final _Tables _t;

  int _endOf(List<int> starts, int k) =>
      k + 1 < starts.length ? starts[k + 1] : _itemCount;

  late final Float64List declared = () {
    final (starts, extents) = (_t.runStart, _t.runExtent);
    final sums = Float64List(starts.length);
    var sum = 0.0;
    for (var r = 0; r < sums.length; r++) {
      sums[r] = sum;
      if (extents[r].isNaN) continue;
      sum += (_endOf(starts, r) - starts[r]) * extents[r];
    }
    return sums;
  }();

  late final _MeasuringItems measuring = () {
    final t = _t;
    final starts = <int>[];
    final kinds = <int>[];
    final ends = <int>[];
    var s = 0;
    for (var r = 0; r < t.runStart.length; r++) {
      if (!t.runExtent[r].isNaN) continue;
      final end = _endOf(t.runStart, r);
      for (var i = t.runStart[r]; i < end; i = ends.last) {
        while (_endOf(t.segStart, s) <= i) {
          s++;
        }
        starts.add(i);
        kinds.add(_estimateKind(t.segFlags[s], t.segSectionDepth[s]));
        ends.add(math.min(end, _endOf(t.segStart, s)));
      }
    }
    final counts = Int32List((starts.length + 1) * mzEstimateKinds);
    for (var k = 0; k < starts.length; k++) {
      _MeasuringItems._addTo(counts, k, kinds[k], ends[k] - starts[k]);
    }
    return _MeasuringItems(starts, kinds, counts);
  }();
}

// The single pass over the items of [MzSliverIndex.of], which writes segments
// and extent runs.
final class _IndexCompiler {
  final _writer = _TableWriter();
  final pinnedIndicesSorted = <int>[];
  final _sectionIndices = <int>[];
  final _sectionDepths = <int>[];
  final _closes = <int, int>{};
  Map<int, int>? anchorOfFooter;
  Map<int, List<int>>? footersByDepth;
  List<int>? topLevelFooters;
  int maxDepth = -1;
  double maxHeaderDeclared = 0;

  // Whether a section start or footer that does not pin, or a header
  // level that its pin depth does not show, was seen: the section tables
  // then differ from the pin tables.
  bool _loose = false;

  // The innermost open section of a level-based compile ([place]).
  _OpenSection? _open;

  // The kind of the plain items last placed: more of them join their segment.
  MzSliverItemKind? _runKind;

  void _closeTo(int level) {
    while (_open != null && _open!.level >= level) {
      _open = _open!.around;
    }
  }

  /// Records the [count] items from [i] of one [kind] and declared [extent]
  /// (NaN to measure), with the open-header stack of [MzSliverItemKind].
  ///
  /// A header or footer is one item.
  void place(int i, int count, MzSliverItemKind kind, double extent) {
    if (count == 0) return;
    _writer.extents(count, extent);
    if (identical(kind, _runKind)) {
      _writer._rows += count;
      return;
    }
    _runKind = kind.isItem ? kind : null;
    if (kind.endsFrom case final level?) _closeTo(level);
    if (kind.isItem) {
      _writer.rows(count, 0, -1, _open?.pin ?? -1, _open?.item ?? -1, -1);
      return;
    }
    final level = kind.level!;
    if (kind.closes case final closes?) _closes[i] = closes;
    if (kind.isFooter) {
      final matched = _open?.level == level ? _open : null;
      if (matched != null) _open = matched.around;
      final sectionIdx = matched?.item ?? -1;
      final parentIdx = matched?.pin ?? -1;
      if (!kind.pinned) {
        // A row of the group it closes that scrolls: in the section tables
        // only, so the pinning code never sees it. Store its level in
        // _segDepth so orphan loose footers round-trip through kindAt without
        // losing their level (depthAt still returns -1 when flag == 0).
        _loose = true;
        _writer.rows(1, 0, level, parentIdx, sectionIdx, _kLooseFooter);
        return;
      }
      assert(() {
        if (sectionIdx >= 0 && parentIdx != sectionIdx) {
          throw FlutterError.fromParts([
            ErrorSummary(
              'MzSliverIndex.compile: the footer at index $i closes a header '
              'that does not pin.',
            ),
            ErrorDescription(
              'It closes the header at index $sectionIdx, which is not pinned. '
              'A footer pins while its group is in view, and only a pinned '
              'header opens a group that pins.',
            ),
            ErrorHint(
              'Pin the header (MzSliverItemKind.header(pinned: true)), or end '
              'the group with an item row instead of a footer.',
            ),
          ]);
        }
        return true;
      }(), 'checks a footer names a header');
      final depth = parentIdx < 0 ? 0 : (matched?.pinDepth ?? -1);
      if (depth > maxDepth) maxDepth = depth;
      pinnedIndicesSorted.add(i);
      if (parentIdx >= 0) {
        (anchorOfFooter ??= <int, int>{})[i] = parentIdx;
      } else {
        (topLevelFooters ??= <int>[]).add(i);
      }
      ((footersByDepth ??= <int, List<int>>{})[depth] ??= <int>[]).add(i);
      _writer.rows(
        1,
        mzPinFooterFlag,
        depth,
        parentIdx,
        sectionIdx,
        matched?.level ?? level,
      );
      return;
    }
    final top = _open;
    final sectionIdx = top?.item ?? -1;
    final parentIdx = top?.pin ?? -1;
    final pinDepth = top?.pinDepth ?? -1;
    // A header, pinned or not: its section depth is its level.
    final int depth;
    if (kind.pinned) {
      depth = parentIdx < 0 ? 0 : pinDepth + 1;
      assert(
        depth >= 0 && depth <= _kMaxLevel,
        'MzSliverIndex.compile: header $i effective depth $depth out '
        'of range [0, $_kMaxLevel]',
      );
      if (depth > maxDepth) maxDepth = depth;
      if (extent > maxHeaderDeclared) maxHeaderDeclared = extent;
      pinnedIndicesSorted.add(i);
      if (depth != level) _loose = true;
    } else {
      depth = -1;
      _loose = true;
    }
    _writer.rows(
      1,
      kind.pinned ? mzPinHeaderFlag : 0,
      depth,
      parentIdx,
      sectionIdx,
      level,
    );
    final (pin, at) = kind.pinned ? (i, depth) : (parentIdx, pinDepth);
    _open = _OpenSection(top, level, i, pin, at);
    _sectionIndices.add(i);
    _sectionDepths.add(_open!.depth);
  }

  MzSliverIndex finish() {
    final t = _writer.finish();
    final sections = _startsAt(_sectionIndices, _sectionDepths);
    if (!_loose) return MzSliverIndex._(this, t, sections, sections);
    final pins = [
      for (var k = 0; k < t.segFlags.length; k++)
        if (t.segFlags[k] == mzPinHeaderFlag) k,
    ];
    final headers = _startsAt(
      [for (final k in pins) t.segStart[k]],
      [for (final k in pins) t.segDepth[k]],
    );
    return MzSliverIndex._(this, t, headers, sections);
  }
}

// A section that [_IndexCompiler.place] opened in the one [around] it. One
// that pins is its own [pin].
final class _OpenSection {
  _OpenSection(this.around, this.level, this.item, this.pin, this.pinDepth)
    : depth = (around?.depth ?? -1) + 1;

  final _OpenSection? around;
  final int level;
  final int item;
  final int pin;
  final int pinDepth;
  final int depth;
}

// An index's segment and extent-run tables ([MzSliverIndex._segStart]
// and the rest).
typedef _Tables = ({
  Int32List segStart,
  Uint8List segFlags,
  Int16List segDepth,
  Int32List segParent,
  Int32List segSection,
  Int16List segSectionDepth,
  Int32List runStart,
  Float64List runExtent,
});

// Appends rows to new segment and extent tables, joining a row to the
// segment (or run) before it when it continues it.
final class _TableWriter {
  Int32List _segStart = Int32List(16);
  Uint8List _segFlags = Uint8List(16);
  Int16List _segDepth = Int16List(16);
  Int32List _segParent = Int32List(16);
  Int32List _segSection = Int32List(16);
  Int16List _segSectionDepth = Int16List(16);
  int _segs = 0;
  int _rows = 0;

  // Whether the last segment holds plain items, which the next ones may
  // join.
  bool _lastIsItems = false;

  Int32List _runStart = Int32List(16);
  Float64List _runExtent = Float64List(16);
  int _runs = 0;
  int _extentRows = 0;

  /// Appends [count] rows of one pin [flag], pin [depth], pin [parent],
  /// [section] and [sectionDepth].
  ///
  /// Plain items (flag 0, both depths -1) join the segment before them when it
  /// has the same parents.
  void rows(
    int count,
    int flag,
    int depth,
    int parent,
    int section,
    int sectionDepth,
  ) {
    if (count == 0) return;
    final items = flag == 0 && depth == -1 && sectionDepth == -1;
    if (items && _lastIsItems) {
      final last = _segs - 1;
      if (_segParent[last] == parent && _segSection[last] == section) {
        _rows += count;
        return;
      }
    }
    if (_segs == _segStart.length) _resizeSegments(_segs * 2);
    final k = _segs++;
    _segStart[k] = _rows;
    _segFlags[k] = flag;
    _segDepth[k] = depth;
    _segParent[k] = parent;
    _segSection[k] = section;
    _segSectionDepth[k] = sectionDepth;
    _rows += count;
    _lastIsItems = items;
  }

  /// Appends [count] rows of declared [extent] (NaN to measure), joining
  /// the run before when it has the same extent.
  void extents(int count, double extent) {
    if (count == 0) return;
    if (_runs > 0) {
      final last = _runExtent[_runs - 1];
      if (last == extent || (last.isNaN && extent.isNaN)) {
        _extentRows += count;
        return;
      }
    }
    if (_runs == _runStart.length) _resizeRuns(_runs * 2);
    _runStart[_runs] = _extentRows;
    _runExtent[_runs++] = extent;
    _extentRows += count;
  }

  void _resizeRuns(int size) {
    _runStart = Int32List(size)..setRange(0, _runs, _runStart);
    _runExtent = Float64List(size)..setRange(0, _runs, _runExtent);
  }

  void _resizeSegments(int size) {
    final n = _segs;
    _segStart = Int32List(size)..setRange(0, n, _segStart);
    _segFlags = Uint8List(size)..setRange(0, n, _segFlags);
    _segDepth = Int16List(size)..setRange(0, n, _segDepth);
    _segParent = Int32List(size)..setRange(0, n, _segParent);
    _segSection = Int32List(size)..setRange(0, n, _segSection);
    _segSectionDepth = Int16List(size)..setRange(0, n, _segSectionDepth);
  }

  // The tables of the rows written.
  _Tables finish() {
    // The tables are views of the buffers, trimmed first when their slack
    // is large.
    final n = _segs;
    if (_segStart.length - n > (n >> 3) + 64) _resizeSegments(n);
    if (_runStart.length - _runs > (_runs >> 3) + 64) _resizeRuns(_runs);
    return (
      segStart: Int32List.sublistView(_segStart, 0, n),
      segFlags: Uint8List.sublistView(_segFlags, 0, n),
      segDepth: Int16List.sublistView(_segDepth, 0, n),
      segParent: Int32List.sublistView(_segParent, 0, n),
      segSection: Int32List.sublistView(_segSection, 0, n),
      segSectionDepth: Int16List.sublistView(_segSectionDepth, 0, n),
      runStart: Int32List.sublistView(_runStart, 0, _runs),
      runExtent: Float64List.sublistView(_runExtent, 0, _runs),
    );
  }
}

/// The main-axis space laid out before items of an `MzSliver`
/// (`MzSliver.sectionSpacing`): only the items with space before them are
/// stored, so its size follows the sections, not the item count.
///
/// Read by the layouts as `space?[index] ?? 0`.
@internal
final class MzSectionSpace {
  /// Creates an [MzSectionSpace] storing positive gaps before sorted, distinct
  /// item indices.
  MzSectionSpace(this._at, this._gaps)
    : assert(_at.length == _gaps.length, 'one gap per item');

  /// Creates an [MzSectionSpace] from a map of item indices to positive gaps,
  /// returning [empty] when [gaps] is empty.
  factory MzSectionSpace.fromGaps(Map<int, double> gaps) {
    if (gaps.isEmpty) return empty;
    final at = Int32List.fromList(gaps.keys.toList()..sort());
    final values = Float64List(at.length);
    for (var k = 0; k < at.length; k++) {
      values[k] = gaps[at[k]]!;
    }
    return MzSectionSpace(at, values);
  }

  /// Empty spacing (no gaps before any item).
  static final MzSectionSpace empty = MzSectionSpace(
    Int32List(0),
    Float64List(0),
  );

  final Int32List _at;
  final Float64List _gaps;

  // The place in [_at] last found: reads in item order find the next one
  // without a search. Not part of the space's value.
  int _cursor = 0;

  /// The number of items with space before them.
  int get length => _at.length;

  int _seek(int target) {
    final (at, n) = (_at, _at.length);
    var k = _cursor;
    if (k > 0 && at[k - 1] >= target) {
      k = mzLowerBound(at, target);
    } else {
      for (final stop = k + 4; k < n && at[k] < target; k++) {
        if (k == stop) return _cursor = mzLowerBound(at, target);
      }
    }
    return _cursor = k;
  }

  /// Space before item [index], or after the last item when [index] is the item
  /// count; 0 when none.
  ///
  /// O(1) for reads in item order, else O(log length).
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  double operator [](int index) {
    final k = _seek(index);
    return k < _at.length && _at[k] == index ? _gaps[k] : 0;
  }

  /// The first item after [index] with space before it, or a number past any
  /// item.
  int after(int index) {
    final k = _seek(index + 1);
    return k < _at.length ? _at[k] : 0x3fffffff;
  }

  /// The first item [a] and [b] (null for none) lay out other space before, or
  /// a number past any item.
  static int sameBefore(MzSectionSpace? a, MzSectionSpace? b) {
    if (identical(a, b)) return 0x3fffffff;
    final (x, y) = (a ?? empty, b ?? empty);
    for (var i = -1; ;) {
      final (at, other) = (x.after(i), y.after(i));
      if (at != other || at == 0x3fffffff || x[at] != y[at]) {
        return math.min(at, other);
      }
      i = at;
    }
  }

  /// Returns whether [a] and [b] lay out the same space (null for none).
  static bool same(MzSectionSpace? a, MzSectionSpace? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (var k = 0; k < a.length; k++) {
      if (a._at[k] != b._at[k] || a._gaps[k] != b._gaps[k]) return false;
    }
    return true;
  }
}
