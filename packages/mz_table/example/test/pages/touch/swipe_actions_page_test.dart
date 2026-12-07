import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/pages/touch/swipe_actions_page.dart';

import '../page_test_utils.dart';

void main() {
  testWidgets('a touch swipe reveals Delete; Undo puts the row back', (
    tester,
  ) async {
    await pumpPage(tester, 'swipe-actions');
    final first = shownItems<Employee>().first;
    await tester.drag(rowOf<Employee>(first), const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(shownItems<Employee>(), isNot(contains(first)));
    expect(find.textContaining('rows: 19'), findsOneWidget);
    await tapButton(tester, 'Undo delete');
    expect(shownItems<Employee>().first, first);
    await unmountPage(tester);
  });

  testWidgets('a swipe toward the end flags the row', (tester) async {
    await pumpPage(tester, 'swipe-actions');
    final first = shownItems<Employee>().first;
    await tester.drag(rowOf<Employee>(first), const Offset(300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flag'));
    await tester.pumpAndSettle();
    expect(find.textContaining('flagged: 1'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('a rounded strip wraps the default one and still deletes', (
    tester,
  ) async {
    await pumpPage(tester, 'swipe-actions');
    final rounded = find.byKey(const ValueKey('switch-Rounded strip'));
    await tester.ensureVisible(rounded);
    await tester.tap(rounded);
    await tester.pump();
    final first = shownItems<Employee>().first;
    await tester.drag(rowOf<Employee>(first), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.byType(SwipeStrip),
        matching: find.byType(ClipRRect),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(shownItems<Employee>(), isNot(contains(first)));
    await unmountPage(tester);
  });

  testWidgets('the table keeps room on a phone at text scale 2', (
    tester,
  ) async {
    final settings = await pumpPage(
      tester,
      'swipe-actions',
      size: const Size(360, 800),
    );
    settings.textScale = 2;
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(find.byType(MzTable)).height, greaterThan(250));
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('the default phone preset fits <= 320 px and swipes on 390x844', (
    tester,
  ) async {
    await pumpPage(tester, 'swipe-actions', size: const Size(390, 844));
    final table = tester.widget<MzTable>(find.byType(MzTable));
    final width = tester.getSize(find.byType(MzTable)).width;
    final layout = MzColumnPlan(
      table.columns,
      pinning: table.pinning,
    ).solve(width);
    final needed =
        layout.leadingPinnedWidth +
        layout.bodyContentWidth +
        layout.trailingPinnedWidth;
    expect(needed, lessThanOrEqualTo(320));
    expect(needed, lessThanOrEqualTo(width + 0.5));
    expect(find.textContaining('Columns fit'), findsOneWidget);
    await tester.ensureVisible(find.byType(MzTable));
    await tester.pumpAndSettle();
    final first = shownItems<Employee>().first;
    await tester.drag(rowOf<Employee>(first), const Offset(-220, 0));
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });
}
