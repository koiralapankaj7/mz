// FEATURES.md lists every public name of mz_table's three libraries and
// the gallery pages that use it, generated from the barrels
// (lib/features_inventory.dart). This test fails when the file and the
// barrels part; `UPDATE_FEATURES=1 flutter test
// test/features_inventory_test.dart` writes it again.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table_example/features_inventory.dart';

void main() {
  test('FEATURES.md lists exactly the names the barrels export', () {
    final file = File('FEATURES.md');
    final current = file.readAsStringSync();
    final head = current.contains(featuresBegin)
        ? current.substring(0, current.indexOf(featuresBegin))
        : current;
    final inventory = featuresInventory(
      barrels: [
        for (final barrel in [
          'mz_table.dart',
          'material.dart',
          'extension.dart',
        ])
          ('mz_table', '../lib', barrel),
      ],
      // The pages, and the shell around them, which every page shows (the
      // app's theme, the menus).
      pages: [('lib/pages/', ''), ('lib/shell/', 'shell/')],
    );
    final expected = '$head$featuresBegin\n$inventory';
    if (Platform.environment['UPDATE_FEATURES'] == '1') {
      file.writeAsStringSync(expected);
    }
    expect(
      current,
      expected,
      reason:
          'FEATURES.md is out of date: run UPDATE_FEATURES=1 flutter test '
          'test/features_inventory_test.dart',
    );
  });
}
