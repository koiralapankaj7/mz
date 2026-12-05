import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table_example/data/employee.dart';

import '../page_test_utils.dart';

/// The filter row box under the header [title].
Finder _box(WidgetTester tester, String title) {
  final under = headerAt(tester, title);
  return find.byElementPredicate((e) {
    if (e.widget is! EditableText) return false;
    final box = e.renderObject! as RenderBox;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.top > under.dy &&
        rect.top < under.dy + 80 &&
        rect.left - 40 <= under.dx &&
        rect.right >= under.dx - 40;
  }).first;
}

void main() {
  testWidgets('the filter row filters numbers by comparison; filters set '
      'in code show in the readout', (tester) async {
    await pumpPage(tester, 'filter-row', rowCount: 15);
    final all = shownItems<Employee>().length;
    await tester.enterText(_box(tester, 'Salary'), '>=80000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.ensureVisible(find.text('Clear filters'));
    await tester.pump();
    final shown = shownItems<Employee>();
    expect(shown.length, lessThan(all));
    expect(shown.every((e) => e.salary >= 80000), isTrue);
    expect(find.textContaining('salary: ">=80000"'), findsOneWidget);

    await tapButton(tester, 'Clear filters');
    expect(shownItems<Employee>().length, all);
    await tapButton(tester, 'Set filters in code');
    final coded = shownItems<Employee>();
    expect(
      coded.every(
        (e) =>
            e.salary >= 80000 &&
            e.active &&
            {'Engineering', 'Sales'}.contains(e.department),
      ),
      isTrue,
    );
    await unmountPage(tester);
  });

  testWidgets('the quick filter matches every word in the visible columns', (
    tester,
  ) async {
    await pumpPage(tester, 'quick-filter', rowCount: 200);
    await tapButton(tester, '"eng toronto"');
    final shown = shownItems<Employee>();
    expect(shown, isNotEmpty);
    expect(shown.every((e) => e.city == 'Toronto'), isTrue);
    await tapButton(tester, 'Show City');
    expect(shownItems<Employee>(), isEmpty);
    expect(find.text('No row matches'), findsOneWidget);
    await tapButton(tester, 'Show City');
    expect(shownItems<Employee>(), isNotEmpty);

    await tapButton(tester, 'Clear');
    await tester.enterText(find.byKey(const ValueKey('search')), 'ada');
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      shownItems<Employee>().every(
        (e) =>
            e.name.toLowerCase().contains('ada') ||
            e.city.toLowerCase().contains('ada') ||
            e.country.toLowerCase().contains('ada') ||
            e.role.toLowerCase().contains('ada') ||
            e.department.toLowerCase().contains('ada'),
      ),
      isTrue,
    );
    await unmountPage(tester);
  });

  testWidgets('the value filter counts what the other filters keep', (
    tester,
  ) async {
    await pumpPage(tester, 'value-filter', rowCount: 60);
    await tapButton(tester, 'Engineering only');
    final engineers = shownItems<Employee>();
    expect(engineers.every((e) => e.department == 'Engineering'), isTrue);
    await tester.tapAt(
      headerAt(tester, 'City'),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filter…'));
    await tester.pumpAndSettle();
    final city = engineers.first.city;
    final count = engineers.where((e) => e.city == city).length;
    expect(find.textContaining('$count'), findsWidgets);
    expect(find.text('(Select all)'), findsOneWidget);
    await unmountPage(tester);
  });
}
