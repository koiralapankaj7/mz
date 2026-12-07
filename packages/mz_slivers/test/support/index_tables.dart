import 'dart:collection';
import 'dart:math' as math;

import 'package:mz_slivers/src/data/mz_sliver_index.dart';

/// The per-item tables of an [MzSliverIndex], as lists, for tests: the
/// index keeps segments, not per-item tables ([debugTables]).
extension IndexTables on MzSliverIndex {
  List<int> get flags => debugTables()['flags']! as List<int>;
  List<int> get depths => debugTables()['depths']! as List<int>;
  List<int> get parentIndex => debugTables()['parentIndex']! as List<int>;
  List<int> get sectionParentIndex =>
      debugTables()['sectionParentIndex']! as List<int>;
  List<int> get sectionDepths => debugTables()['sectionDepths']! as List<int>;

  /// The declared extents, NaN where none.
  List<double> get declared => [
    for (final e in debugTables()['declared']! as List<double?>)
      e ?? double.nan,
  ];

  /// Read-only per-item tables and the index's other tables, keyed by
  /// name, for tests that compare two indexes. O(itemCount).
  Map<String, Object?> debugTables() {
    List<int> perItem(int Function(int) read) =>
        List<int>.unmodifiable([for (var i = 0; i < itemCount; i++) read(i)]);
    // The unread ranges, found a range at a time.
    final unread = <(int, int)>[];
    for (var i = 0; i < itemCount; i = math.max(i + 1, unreadEnd(i))) {
      if (unreadEnd(i) > i) unread.add((i, unreadEnd(i)));
    }
    return <String, Object?>{
      'itemCount': itemCount,
      'flags': perItem(flagsAt),
      'depths': perItem(depthAt),
      'parentIndex': perItem(pinParentAt),
      // NaN never equals itself, so undeclared extents compare as null.
      'declared': List<double?>.unmodifiable([
        for (var i = 0; i < itemCount; i++) declaredExtentAt(i),
      ]),
      'pinnedIndicesSorted': UnmodifiableListView<int>(pinnedIndicesSorted),
      'headerIndices': UnmodifiableListView<int>(headerIndices),
      'headerBoundaries': headerBoundaries.asUnmodifiableView(),
      'anchorOfFooter': anchorOfFooter == null
          ? null
          : UnmodifiableMapView<int, int>(anchorOfFooter!),
      'footersByDepth': footersByDepth == null
          ? null
          : UnmodifiableMapView<int, List<int>>(footersByDepth!),
      'sortedFooterDepths': UnmodifiableListView<int>(sortedFooterDepths),
      'maxPinDepth': maxPinDepth,
      'hasHeaders': hasHeaders,
      'hasFooters': hasFooters,
      'hasLooseSections': hasLooseSections,
      'sectionIndices': UnmodifiableListView<int>(sectionIndices),
      'sectionParentIndex': perItem(sectionParentAt),
      'sectionDepths': perItem(sectionDepthAt),
      'sectionBoundaries': sectionBoundaries.asUnmodifiableView(),
      'unread': List<(int, int)>.unmodifiable(unread),
    };
  }
}
