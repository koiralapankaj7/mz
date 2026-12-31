// The app side of a row selection for the new table's tests: the selected
// rows an app holds, and what the table shows of them.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import 'table_harness.dart';

/// The selected rows an app holds.
class AppRows extends ValueNotifier<MzSelectedRows> {
  /// Starts with no row selected, or with the given ones.
  AppRows([super._value = MzSelectedRows.none]);

  /// The selected row keys; with [MzSelectedRows.all] the excluded ones.
  Set<Object?> get rows => value.keys;

  /// Whether every row but [rows] is selected.
  bool get allRows => value.all;

  /// Takes a report (a tear-off for onChanged).
  // ignore: use_setters_to_change_properties
  void take(MzSelectedRows rows) => value = rows;
}

/// Builds [builder] with the rows [rows] holds, again on each change.
class AppRowsBuilder extends StatelessWidget {
  /// Creates the builder.
  const AppRowsBuilder({required this.rows, required this.builder, super.key});

  /// What the app holds.
  final AppRows rows;

  /// Builds the table with the held rows.
  final Widget Function(BuildContext context, MzSelectedRows selected) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: rows,
    builder: (context, selected, _) => builder(context, selected),
  );
}

/// The indexes of the shown data rows that show selected: what the table
/// shows of the app's rows.
Set<int> shownSelected(WidgetTester tester) => {
  for (final row in rowsOf(tester, role: MzTableRowRole.data))
    if (row.selected ?? false) row.index,
};
