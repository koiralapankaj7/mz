import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table_example/data/employee.dart';

import '../page_test_utils.dart';

void main() {
  testWidgets('the pager slices the sorted rows and moves between pages', (
    tester,
  ) async {
    await pumpPage(tester, 'pagination', rowCount: 60);
    final first = shownItems<Employee>();
    expect(first, hasLength(lessThanOrEqualTo(25)));
    await tapButton(tester, 'Sort by salary');
    final top = shownItems<Employee>().first;
    await tapButton(tester, 'Last');
    final last = shownItems<Employee>();
    expect(last, isNot(contains(top)));
    // The whole set is sorted: the last page holds the smallest salaries.
    expect(last.every((e) => e.salary <= top.salary), isTrue);
    expect(find.textContaining('page 3 of 3'), findsOneWidget);

    await choose(
      tester,
      'Under the table',
      'After the last row (a custom row)',
    );
    expect(find.byType(MzTablePager), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('load more: the button pages in rows, the end note ends it', (
    tester,
  ) async {
    await pumpPage(tester, 'load-more', rowCount: 45);
    await choose(tester, 'Infinite scroll trigger', '"Load more" button');
    expect(find.textContaining('loaded 30 of 45'), findsOneWidget);
    await tapButton(tester, 'Load next page');
    expect(
      find.textContaining('loaded 30 of 45 rows in 1 pages; loading'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('loaded 45 of 45'), findsOneWidget);
    await tapButton(tester, 'Reveal last row');
    await tester.pumpAndSettle();
    expect(find.text('All 45 rows loaded'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('infinite scroll loads the next page as its row shows', (
    tester,
  ) async {
    await pumpPage(tester, 'load-more', rowCount: 45);
    await tapButton(tester, 'Start over');
    // Scroll to the end: the load-more row builds and asks.
    await tester.drag(anyTable, const Offset(0, -3000));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('loaded 45 of 45'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('lazy rows load as they show; select all takes unloaded ones', (
    tester,
  ) async {
    await pumpPage(tester, 'lazy-data', rowCount: 500);
    // Before the first answer the rows are placeholders.
    expect(shownItems<Employee>(), isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(shownItems<Employee>(), isNotEmpty);
    await tester.drag(anyTable, const Offset(0, -4000));
    await tester.pump();
    final scrolled = shownItems<Employee>();
    await tester.pump(const Duration(seconds: 1));
    expect(shownItems<Employee>().length, greaterThan(scrolled.length));
    await tester.pumpAndSettle();

    // A row in the body: the cache extent builds rows above the header.
    final below = headerBottom(tester, 'Name');
    final row = shownItems<Employee>().firstWhere(
      (e) => tester.getRect(rowOf(e).first).top >= below,
    );
    await clickCell(tester, row, 'Name');
    expect(find.text('selection: 1 rows'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.keyA, control: true);
    await tester.pump();
    expect(find.textContaining('selection: all rows except 0'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('infinite scroll loads a page only near the end', (tester) async {
    await pumpPage(tester, 'load-more', rowCount: 500);
    // Several latencies without scrolling: the first page stays alone.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 800));
    }
    expect(find.textContaining('loaded 30 of 500 rows'), findsOneWidget);
    // Scrolling to the end asks for the next page.
    await tester.drag(anyTable, const Offset(0, -3000));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 800));
    }
    expect(find.textContaining('loaded 60 of 500 rows'), findsOneWidget);
    await unmountPage(tester);
  });
}
