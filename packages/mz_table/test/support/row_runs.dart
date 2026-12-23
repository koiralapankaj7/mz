// The runs of a test's rows, as a data layer that knows its groups hands them
// to the table.

import 'package:mz_table/mz_table.dart';

/// The runs of rows of [kinds], in the groups [levels] name
/// ([MzTableRowRunAdder]); without them, in the group last opened.
MzTableRowRuns rowRunsOf(
  Iterable<MzTableRowKind> kinds, [
  Iterable<int?>? levels,
]) => MzTableRowRuns.build((add) {
  var run = MzTableRowKind.row;
  int? level;
  var count = 0;
  final levelOf = levels?.iterator;
  for (final kind in kinds) {
    levelOf?.moveNext();
    final at = levelOf?.current;
    if (kind != run || at != level || kind.isGroup || kind.isGroupFooter) {
      if (count > 0) add(count, kind: run, level: level);
      (run, level, count) = (kind, at, 0);
    }
    count++;
  }
  if (count > 0) add(count, kind: run, level: level);
});
