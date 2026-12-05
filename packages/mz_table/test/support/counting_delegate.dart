// A 100,000-row delegate of the new table that counts every call the table
// makes into it, for cost tests that fail when one event reads O(rows):
// the rows of perf_harness.dart, with the counts in [DelegateCalls] (the
// legacy test/legacy/support/counting_delegate.dart, without its row
// type: cells read [bigRows] by index).

import 'package:mz_table/mz_table.dart';

import 'perf_harness.dart';

/// The data rows of [rows], keyed by id, that count their calls into
/// [calls]. A new instance per parent build, as apps write it.
class CountingDelegate extends MzTableDelegate {
  CountingDelegate(this.rows, this.calls);

  final List<PRow> rows;
  final DelegateCalls calls;

  @override
  int get rowCount => rows.length;

  @override
  MzTableRowKind rowKindAt(int index) {
    calls.rowKindAt++;
    return MzTableRowKind.row;
  }

  @override
  Object? rowKey(int index) {
    calls.rowKey++;
    return rows[index].id;
  }

  /// O(1), as a real source's key index.
  @override
  int? indexOfRowKey(Object key) {
    calls.indexOfRowKey++;
    return key is int && key >= 0 && key < rows.length ? key : null;
  }
}
