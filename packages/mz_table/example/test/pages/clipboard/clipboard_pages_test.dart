// Each clipboard page under the pointer and the keys (exercisePage), the
// first test of the folder; gallery_test opens every page too. Then the
// export's preview, which follows the view the table shows.

import 'package:flutter_test/flutter_test.dart';

import '../page_test_utils.dart';

void main() {
  for (final id in ['clipboard', 'export']) {
    testWidgets(
      '$id takes a click and the arrow keys',
      (tester) => exercisePage(tester, id),
    );
  }

  testWidgets('the export writes the shown columns, groups and totals', (
    tester,
  ) async {
    await pumpPage(tester, 'export', rowCount: 30);
    final csv = readout('ID,Name');
    expect(csv.split('\r\n').first, startsWith('ID,Name,Department,Level'));
    expect(csv, contains('\r\nTotal,'), reason: 'the totals row');
    await tapButton(tester, 'Group by Department');
    expect(readout('ID,Name'), contains('\r\nDepartment: '));
    await tapButton(tester, 'Show City column');
    expect(readout('ID,Name').split('\r\n').first, isNot(contains('City')));
    await unmountPage(tester);
  });
}
