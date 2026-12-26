// The groups of the scenes of frame_gate.dart, handed over by runs, as the
// guide advises for large tables: new data then costs the groups, not the
// rows.
//
// tool/gate.py also builds frame_gate.dart with an earlier version of mz_table.
// That one has no runs, so it gets a file of its own in the place of this one.

import 'package:mz_table/mz_table.dart';

/// The rows of a table of [outers] groups (level 0), each of [inners] groups
/// (level 1) of [rows] rows. A group's own row is before its rows, and
/// [groupAt] tells what it shows.
MzTableDelegate gateGroups({
  required int outers,
  required int inners,
  required int rows,
  required MzTableGroup? Function(int index) groupAt,
}) => MzTableBuilderDelegate(
  rowCount: outers * (1 + inners * (1 + rows)),
  rowRuns: MzTableRowRuns.build((add) {
    for (var outer = 0; outer < outers; outer++) {
      add(1, kind: const .group(level: 0));
      for (var inner = 0; inner < inners; inner++) {
        add(1, kind: const .group(level: 1));
        add(rows);
      }
    }
  }),
  groupAt: groupAt,
);
