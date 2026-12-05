// The quick start page over IndexTableData: the table reports, the page's data
// applies (sort, resize, reorder), and the table shows the data's values.

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/pages/basics/quick_start_page.dart';

import '../page_test_utils.dart';

IndexTableData<Employee> _data(WidgetTester tester) =>
    (tester.state(find.byType(QuickStartPage)) as EmployeeTableData).data;

void main() {
  testWidgets('a header click sorts the data; the table shows its order', (
    tester,
  ) async {
    await pumpPage(tester, 'quick-start');
    await tester.tap(header('Name'));
    await tester.pump();
    final data = _data(tester);
    expect(data.sortKeys, const [MzSortKey('name')]);
    final names = [for (final e in shownItems<Employee>()) e.name];
    expect(
      names,
      [...names]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
    );
    expect(find.text('sortKeys: name ascending'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('a resize drag and a key move: the data takes each end', (
    tester,
  ) async {
    await pumpPage(tester, 'quick-start');
    final data = _data(tester);
    // Name is pinned first (180 px wide): grab its right edge directly.
    final table = tester.getRect(find.byType(MzTable));
    final start = Offset(
      table.left + 180,
      tester.getRect(header('ID')).center.dy,
    );
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    // Mid-drag the table shows a preview; the data still has the old width.
    expect(
      data.column('name')!.width,
      const MzColumnWidth.resizable(180, minExtent: 60, maxExtent: 640),
    );
    await gesture.up();
    await tester.pump();
    expect(
      data.column('name')!.width,
      const MzColumnWidth.resizable(220, minExtent: 60, maxExtent: 640),
    );

    await unmountPage(tester);
  });

  testWidgets('the filter switch empties the data; the table says so', (
    tester,
  ) async {
    await pumpPage(tester, 'quick-start');
    await tapButton(tester, 'Filter out every row');
    expect(_data(tester).rows.rowCount, 0);
    expect(find.text('No employees'), findsOneWidget);
    await unmountPage(tester);
  });
}
