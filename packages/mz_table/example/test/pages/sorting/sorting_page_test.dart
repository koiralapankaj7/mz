import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table_example/data/employee.dart';

import '../page_test_utils.dart';

bool _sorted<T extends Comparable<Object>>(List<T> values, {bool up = true}) {
  for (var i = 1; i < values.length; i++) {
    final c = values[i - 1].compareTo(values[i]);
    if (up ? c > 0 : c < 0) return false;
  }
  return true;
}

void main() {
  testWidgets('header clicks sort up, down, then off; Shift adds a key', (
    tester,
  ) async {
    await pumpPage(tester, 'sorting');
    final start = [for (final e in shownItems<Employee>()) e.id];
    await tester.tapAt(headerAt(tester, 'Salary'));
    await tester.pump();
    expect(_sorted([for (final e in shownItems<Employee>()) e.salary]), isTrue);
    expect(find.text('sortKeys: 1. salary ascending'), findsOneWidget);
    await tester.tapAt(headerAt(tester, 'Salary'));
    await tester.pump();
    expect(
      _sorted([for (final e in shownItems<Employee>()) e.salary], up: false),
      isTrue,
    );
    await tester.tapAt(headerAt(tester, 'Salary'));
    await tester.pump();
    expect([for (final e in shownItems<Employee>()) e.id], start);

    await tester.tapAt(headerAt(tester, 'Department'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.tapAt(headerAt(tester, 'Salary'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pump();
    expect(
      find.text('sortKeys: 1. department ascending, 2. salary ascending'),
      findsOneWidget,
    );
    final shown = shownItems<Employee>();
    for (var i = 1; i < shown.length; i++) {
      final a = shown[i - 1];
      final b = shown[i];
      final byDept = a.department.compareTo(b.department);
      expect(byDept <= 0, isTrue);
      if (byDept == 0) expect(a.salary <= b.salary, isTrue);
    }
    await unmountPage(tester);
  });

  testWidgets('Level sorts by its value; unsortable columns ignore clicks', (
    tester,
  ) async {
    await pumpPage(tester, 'sorting');
    await tapButton(tester, 'sortKeys = [level]');
    expect(
      _sorted([for (final e in shownItems<Employee>()) e.level.index]),
      isTrue,
    );
    await tapButton(tester, 'sortKeys = []');
    await tester.tapAt(
      headerAt(tester, 'Active'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(find.text('sortKeys: []'), findsOneWidget);
    await unmountPage(tester);
  });
}
