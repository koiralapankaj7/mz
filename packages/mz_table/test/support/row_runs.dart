// The runs of a test's rows, as a data layer that knows its groups hands them
// to the table.

import 'package:mz_table/mz_table.dart';

/// The runs of rows of [kinds].
MzTableRowRuns rowRunsOf(Iterable<MzTableRowKind> kinds) =>
    MzTableRowRuns.build((add) {
      var run = MzTableRowKind.row;
      var count = 0;
      for (final kind in kinds) {
        if (kind != run || kind.isGroup || kind.isGroupFooter) {
          if (count > 0) add(count, kind: run);
          (run, count) = (kind, 0);
        }
        count++;
      }
      if (count > 0) add(count, kind: run);
    });
