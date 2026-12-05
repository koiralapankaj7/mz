// The smallest 2.0 table, for the bundle-size check (tool/performance/
// bundle_size.py): three painted text columns and no feature turned on.
// What this build weighs is what a plain read-only 2.0 table costs an app;
// a feature an app never turns on must add nothing to it (each settings
// object makes its own feature).

import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

void main() => runApp(
  Directionality(
    textDirection: TextDirection.ltr,
    child: MzTable.builder(
      rowCount: 1000,
      columns: [
        MzColumn(id: 'id', title: 'Id', text: (i) => '$i'),
        MzColumn(id: 'name', title: 'Name', text: (i) => 'Row $i'),
        MzColumn(id: 'amount', title: 'Amount', text: (i) => '${i * 7}'),
      ],
    ),
  ),
);
