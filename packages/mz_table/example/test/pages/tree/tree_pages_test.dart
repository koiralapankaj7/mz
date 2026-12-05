import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/pages/tree/employee_detail_panel.dart';

import '../page_test_utils.dart';

void main() {
  testWidgets('tree rows: roots, Arrow Right opens a branch, a filter keeps '
      'the managers', (tester) async {
    await pumpPage(tester, 'tree-rows');
    final roots = shownItems<Employee>();
    expect(roots.every((e) => e.managerId == null), isTrue);
    await clickCell(tester, roots.first, 'Role');
    // The log reads the focused row's MzTreeNode from the delegate.
    expect(
      find.textContaining(
        'cursor.focusRow = ${roots.first.id} (depth 0, '
        'closed)',
      ),
      findsOneWidget,
    );
    await press(tester, LogicalKeyboardKey.arrowRight);
    final open = shownItems<Employee>();
    expect(open.length, greaterThan(roots.length));
    expect(open[1].managerId, roots.first.id);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(shownItems<Employee>(), roots);
    await tapButton(tester, 'Filter role "Developer"');
    final filtered = shownItems<Employee>();
    expect(
      filtered
          .where((e) => e.managerId != null)
          .every((e) => e.role.contains('Developer')),
      isTrue,
    );
    await tapButton(tester, 'Expand all');
    await tapButton(tester, 'Clear filters');
    expect(shownItems<Employee>().length, greaterThan(roots.length));
    await unmountPage(tester);
  });

  testWidgets('tree rows: the page opens branches and sorts siblings '
      'through TableData', (tester) async {
    await pumpPage(tester, 'tree-rows');
    await tapButton(tester, 'Expand manager 1');
    final open = shownItems<Employee>();
    expect(open.where((e) => e.managerId == 1), isNotEmpty);
    await tapButton(tester, 'Sort by name');
    final sorted = shownItems<Employee>();
    final reports = [
      for (final e in sorted)
        if (e.managerId == 1) e.name.toLowerCase(),
    ];
    expect(reports, [...reports]..sort());
    await tapButton(tester, 'Collapse all');
    expect(shownItems<Employee>().every((e) => e.managerId == null), isTrue);
    await unmountPage(tester);
  });

  testWidgets('detail rows: Arrow Right opens a panel with its nested table', (
    tester,
  ) async {
    await pumpPage(tester, 'detail-rows');
    final rows = shownItems<Employee>();
    expect(find.byType(EmployeeDetailPanel), findsNothing);
    await clickCell(tester, rows.first, 'Role');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.byType(EmployeeDetailPanel), findsOneWidget);
    expect(find.textContaining('expanded (1): ${rows.first.id}'), findsOne);
    await tapButton(tester, 'collapse all');
    expect(find.byType(EmployeeDetailPanel), findsNothing);
    await tapButton(tester, 'expand first 3');
    expect(find.byType(EmployeeDetailPanel), findsWidgets);
    await unmountPage(tester);
  });
}
