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
/// The list's own, not exported: it reads every item once when the structure is
/// new ([MzSliverChildDelegate.structureChanged]), so the kind and the declared
/// extent of an item count before it shows, and never as the list scrolls.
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
@internal
@immutable
class MzSliverIndex {
  MzSliverIndex._(_IndexCompiler c, _Tables t)
    : itemCount = c.itemCount,
      _segStart = t.segStart,
      _segFlags = t.segFlags,
      _segDepth = t.segDepth,
      _segParent = t.segParent,
      _segSection = t.segSection,
      _segSectionDepth = t.segSectionDepth,
      _runStart = t.runStart,
      _runExtent = t.runExtent,
      pinnedIndicesSorted = c.pinnedIndicesSorted,
      headerIndices = c.headerIndices,
      headerBoundaries = _nextBoundaries(c.headerIndices, c._headerDepths),
      anchorOfFooter = c.anchorOfFooter,
      footersByDepth = c.footersByDepth,
      topLevelFooters = c.topLevelFooters,
      sortedFooterDepths = c.footersByDepth != null
          ? (c.footersByDepth!.keys.toList()..sort())
          : const <int>[],
      maxPinDepth = c.maxDepth,
      hasLooseSections = c._loose,
      sectionIndices = c._sectionIndices,
      sectionBoundaries = _nextBoundaries(c._sectionIndices, c._sectionDepths);

  /// Creates the [MzSliverIndex] of the items of [delegate].
  ///
  /// Uniform items ([MzSliverChildDelegate.uniformItems]) build in `O(1)` with
  /// one run of [MzSliverChildDelegate.itemExtent]; otherwise every item's kind
  /// and declared extent is read, without building widgets.
  factory MzSliverIndex.of(MzSliverChildDelegate delegate) {
    final count = delegate.childCount;
    if (delegate.uniformItems) {
      final extent = _validExtent(0, delegate.itemExtent);
      return (_IndexCompiler(
        count,
      )..place(0, count, MzSliverItemKind.item, extent)).finish();
    }
    if (mzSliverCounters case final counters?) counters.indexItemsRead += count;
    return MzSliverIndex.compileKinds(
      itemCount: count,
      kindAt: delegate.kindOf,
      // With an item extent, headers and footers measure.
      extentAt: delegate.itemExtent == null ? delegate.extentOf : null,
      itemExtent: delegate.itemExtent,
    );
  }

  /// Creates an [MzSliverIndex] compiled from [itemCount] item kinds and
  /// optional extents.
  ///
  /// [kindAt] defaults to [MzSliverItemKind.item] and [extentAt] defaults to
  /// `null` (measured). When provided, [itemExtent] applies to every plain
  /// item without calling [extentAt].
  factory MzSliverIndex.compileKinds({
    required int itemCount,
    MzSliverItemKind Function(int index)? kindAt,
    double? Function(int index)? extentAt,
    double? itemExtent,
  }) {
    RangeError.checkNotNegative(itemCount, 'itemCount');
    final compiler = _IndexCompiler(itemCount);
    for (var i = 0; i < itemCount; i++) {
      final kind = kindAt?.call(i) ?? MzSliverItemKind.item;
      final extent = kind.isItem ? itemExtent : null;
      compiler.place(i, 1, kind, _validExtent(i, extent ?? extentAt?.call(i)));
    }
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
  /// NaN when it self-sizes.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  double declaredAt(int index) => _runExtent[_runOf(index)];

  // The declared extents before each extent run, summed (a run that
  // measures adds none).
  late final Float64List _runSums = () {
    final sums = Float64List(_runStart.length);
    var sum = 0.0;
    for (var r = 0; r < sums.length; r++) {
      sums[r] = sum;
      final extent = _runExtent[r];
      if (extent.isNaN) continue;
      final end = r + 1 < sums.length ? _runStart[r + 1] : itemCount;
      sum += (end - _runStart[r]) * extent;
    }
    return sums;
  }();

  /// The sum of the declared extents of the items before [index], in
  /// O(log extent runs); the items that measure add none.
  double declaredBefore(int index) {
    if (index <= 0) return 0;
    final r = _runOf(index - 1);
    final extent = _runExtent[r];
    return _runSums[r] + (extent.isNaN ? 0 : (index - _runStart[r]) * extent);
  }

  /// The first item from [index] to [end] that measures, or [end]: the items
  /// between all declare their extents, as [index] does.
  ///
  /// O(extent runs between).
  int declaredEndAfter(int index, int end) {
    var r = _runOf(index) + 1;
    while (r < _runStart.length && _runStart[r] < end) {
      if (_runExtent[r].isNaN) return _runStart[r];
      r++;
    }
    return end;
  }

  /// The first item after [index] that is a header, a footer or a section
  /// start, or [itemCount]: the items between share [index]'s segment.
  int segmentEndAfter(int index) {
    final k = _segmentOf(index);
    return k + 1 < _segStart.length ? _segStart[k + 1] : itemCount;
  }

  /// The first item from which on every item declares one same extent, or none
  /// declares any.
  int get uniformFrom => _runStart.isEmpty ? 0 : _runStart.last;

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
    return math.min(end, segmentEndAfter(index));
  }

  /// The first item with no pin flags ([flagsAt] zero: an item or a section
  /// start that does not pin) and no declared extent, or -1.
  ///
  /// O(extent runs + segments).
  int firstUndeclaredUnpinned([int start = 0]) {
    final runs = _runStart.length;
    for (var r = 0; r < runs; r++) {
      if (!_runExtent[r].isNaN) continue;
      final end = r + 1 < runs ? _runStart[r + 1] : itemCount;
      if (end <= start) continue;
      for (
        var i = math.max(_runStart[r], start);
        i < end;
        i = segmentEndAfter(i)
      ) {
        if (flagsAt(i) == 0) return i;
      }
    }
    return -1;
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
    final flag = _segFlags[k];
    final depth = _segSectionDepth[k];
    if (flag & mzPinHeaderFlag != 0) {
      return MzSliverItemKind.header(level: depth);
    }
    if (flag & mzPinFooterFlag != 0) {
      return MzSliverItemKind.footer(level: depth);
    }
    if (depth == _kLooseFooter) {
      return MzSliverItemKind.footer(level: _segDepth[k], pinned: false);
    }
    if (depth >= 0) return MzSliverItemKind.header(level: depth, pinned: false);
    return MzSliverItemKind.item;
  }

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

// The next-boundary table of section [starts] (in item order) at
// [depths] (by place in [starts]): per start, the next start at its
// depth or shallower, or -1. With a monotonic stack of places.
Int32List _nextBoundaries(List<int> starts, List<int> depths) {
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
  return next;
}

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

// The single pass over the items of [MzSliverIndex.compileKinds] and the
// other indexes, which writes segments and extent runs.
final class _IndexCompiler {
  _IndexCompiler(this.itemCount);

  final int itemCount;
  final _writer = _TableWriter();
  final pinnedIndicesSorted = <int>[];
  final headerIndices = <int>[];
  final _headerDepths = <int>[];
  final _sectionIndices = <int>[];
  final _sectionDepths = <int>[];
  Map<int, int>? anchorOfFooter;
  Map<int, List<int>>? footersByDepth;
  List<int>? topLevelFooters;
  int maxDepth = -1;

  // Whether a section start or footer that does not pin, or a header
  // level that its pin depth does not show, was seen: the section tables
  // then differ from the pin tables.
  bool _loose = false;

  // Open section stack of a level-based compile ([place]).
  final _open =
      <({int level, int item, bool pinned, int pinParent, int pinDepth})>[];

  void _closeTo(int level) {
    while (_open.isNotEmpty && _open.last.level >= level) {
      _open.removeLast();
    }
  }

  /// Records the [count] items from [i] of one [kind] and declared [extent]
  /// (NaN to measure), with the open-header stack of [MzSliverItemKind].
  ///
  /// A header or footer is one item.
  void place(int i, int count, MzSliverItemKind kind, double extent) {
    if (count == 0) return;
    _writer.extents(count, extent);
    if (kind.isItem) {
      if (kind.level case final level?) _closeTo(level);
      final top = _open.isEmpty ? null : _open.last;
      _writer.rows(count, 0, -1, top?.pinParent ?? -1, top?.item ?? -1, -1);
      return;
    }
    final level = kind.level!;
    _closeTo(kind.isFooter ? level + 1 : level);
    if (kind.isFooter) {
      final matched = _open.isNotEmpty && _open.last.level == level
          ? _open.removeLast()
          : null;
      final sectionIdx = matched?.item ?? -1;
      final parentIdx = matched?.pinParent ?? -1;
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
        if (sectionIdx >= 0 && !(matched?.pinned ?? false)) {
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
    final top = _open.isEmpty ? null : _open.last;
    final sectionIdx = top?.item ?? -1;
    final parentIdx = top?.pinParent ?? -1;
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
      pinnedIndicesSorted.add(i);
      headerIndices.add(i);
      _headerDepths.add(depth);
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
    _sectionIndices.add(i);
    _sectionDepths.add(level);
    _open.add((
      level: level,
      item: i,
      pinned: kind.pinned,
      pinParent: kind.pinned ? i : parentIdx,
      pinDepth: kind.pinned ? depth : pinDepth,
    ));
  }

  MzSliverIndex finish() => MzSliverIndex._(this, _writer.finish(itemCount));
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

  // The tables of the [itemCount] rows written.
  _Tables finish(int itemCount) {
    assert(
      _rows == itemCount && _extentRows == itemCount,
      'MzSliverIndex row and extent counts must match itemCount',
    );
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

  /// Space before item [index], or after the last item when [index] is the item
  /// count; 0 when none.
  ///
  /// O(1) for reads in item order, else O(log length).
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  double operator [](int index) {
    final at = _at;
    final n = at.length;
    var k = _cursor;
    if (k > n) k = n;
    if (k > 0 && at[k - 1] >= index) {
      k = mzLowerBound(at, index);
    } else {
      for (final stop = k + 4; k < n && at[k] < index; k++) {
        if (k == stop) {
          k = mzLowerBound(at, index);
          break;
        }
      }
    }
    _cursor = k;
    return k < n && at[k] == index ? _gaps[k] : 0;
  }

  /// The first item after [index] with space before it, or a number past any
  /// item.
  int after(int index) {
    final k = mzLowerBound(_at, index + 1);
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
