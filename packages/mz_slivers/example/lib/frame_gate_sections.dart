// The sections of the scenes of frame_gate.dart, handed over by runs, as the
// guide advises for large lists: new data then costs the sections, not the
// rows.
//
// tool/gate.py also builds frame_gate.dart with an earlier version of
// mz_slivers. That one has no runs, so it gets a file of its own in the place
// of this one.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// The sections of a list.
class GateSections {
  /// Sections of a list of [rows] rows: one every [sectionRows] rows, whose
  /// first row [kindOf] makes a header. The one that begins at row [closed]
  /// shows its header alone. Items are [itemExtent] high, and headers too with
  /// [headersDeclare]; else they measure.
  GateSections(
    int rows, {
    required int sectionRows,
    required MzSliverItemKind Function(int row) kindOf,
    required double itemExtent,
    required bool headersDeclare,
    int? closed,
  }) : _runs = MzSliverItemRuns.build((add) {
         final header = headersDeclare ? itemExtent : null;
         for (var row = 0; row < rows; row += sectionRows) {
           add(1, kind: kindOf(row), extent: header);
           if (row == closed) continue;
           add(math.min(sectionRows, rows - row) - 1, extent: itemExtent);
         }
       });

  final MzSliverItemRuns _runs;

  /// The delegate of a list that shows them.
  MzSliverChildBuilderDelegate delegate({
    required Object dataVersion,
    required IndexedWidgetBuilder builder,
    ChildIndexGetter? findChildIndexCallback,
    Object? Function(int index)? revisionBuilder,
  }) => MzSliverChildBuilderDelegate(
    childCount: _runs.itemCount,
    itemRuns: _runs,
    dataVersion: dataVersion,
    findChildIndexCallback: findChildIndexCallback,
    revisionBuilder: revisionBuilder,
    builder: builder,
  );
}
