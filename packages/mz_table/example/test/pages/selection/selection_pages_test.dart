import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table_example/data/employee.dart';

import '../page_test_utils.dart';

void main() {
  testWidgets('row selection: clicks, the checkbox column and select all', (
    tester,
  ) async {
    await pumpPage(tester, 'row-selection');
    final rows = shownItems<Employee>();
    await clickCell(tester, rows[1], 'Name');
    expect(find.textContaining('selected (1): ${rows[1].id}'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await clickCell(tester, rows[3], 'Name');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    expect(find.textContaining('selected (2)'), findsOneWidget);
    await tester.tapAt(checkboxOf(tester, rows[5]));
    await tester.pump();
    expect(find.textContaining('selected (3)'), findsOneWidget);
    await tester.tapAt(headerCheckbox(tester, rows[0], 'Name'));
    await tester.pump();
    expect(find.textContaining('shown rows selected: all'), findsOneWidget);
    await tapButton(tester, 'clear');
    expect(find.textContaining('shown rows selected: none'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('cell and column selection: a cell click, a header click', (
    tester,
  ) async {
    await pumpPage(tester, 'cell-column-selection');
    final rows = shownItems<Employee>();
    await clickCell(tester, rows[2], 'City');
    expect(find.textContaining('cells: 2/city'), findsOneWidget);
    await tester.tapAt(
      headerAt(tester, 'Salary'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(find.textContaining('columns: salary'), findsOneWidget);
    await tapButton(tester, 'clear()');
    expect(find.textContaining('ranges: 0'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('range selection: a drag selects a range, the bar sums it', (
    tester,
  ) async {
    await pumpPage(tester, 'range-selection');
    final rows = shownItems<Employee>();
    final drag = await tester.startGesture(
      cellAt(tester, rows[0], 'Salary'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await drag.moveTo(cellAt(tester, rows[3], 'Salary'));
    await tester.pump();
    await drag.up();
    await tester.pump();
    final sum = rows.take(4).fold<double>(0, (a, e) => a + e.salary);
    expect(find.textContaining('0/salary → 3/salary'), findsOneWidget);
    expect(
      find.textContaining(sum.round().toString().substring(0, 2)),
      findsWidgets,
    );
    expect(find.textContaining('Sum'), findsOneWidget);
    await tapButton(tester, 'clearRanges()');
    expect(find.text('selection.ranges: []'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('select all except: the header selects all 10,000 rows', (
    tester,
  ) async {
    await pumpPage(tester, 'select-all-except');
    final rows = shownItems<Employee>();
    await tester.tapAt(headerCheckbox(tester, rows[0], 'Name'));
    await tester.pump();
    expect(find.textContaining('selected of 10000: 10000'), findsOneWidget);
    await tester.tapAt(checkboxOf(tester, rows[2]));
    await tester.pump();
    expect(find.textContaining('selected of 10000: 9999'), findsOneWidget);
    expect(find.textContaining('all except [${rows[2].id}]'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('select all except, lazy: shown placeholder rows fetch', (
    tester,
  ) async {
    await pumpPage(tester, 'select-all-except');
    await tester.tap(find.text('one page (MzTablePager)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('lazy blocks of 50').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('fetched rows 0-50'), findsOneWidget);
    expect(shownItems<Employee>(), isNotEmpty);
    await unmountPage(tester);
  });
}
