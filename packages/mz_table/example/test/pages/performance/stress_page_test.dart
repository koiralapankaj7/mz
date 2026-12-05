import 'package:flutter_test/flutter_test.dart';

import '../page_test_utils.dart';

void main() {
  testWidgets('100k computed rows sort by a header and scroll by the run', (
    tester,
  ) async {
    await pumpPage(tester, 'stress');
    expect(shownItems<int>().first, 0);
    await tester.tapAt(headerAt(tester, 'Row'));
    await tester.pump();
    await tester.tapAt(headerAt(tester, 'Row'));
    await tester.pump();
    expect(shownItems<int>().first, 99999);
    expect(find.textContaining('sorted row descending'), findsOneWidget);
    await tapButton(tester, 'Clear sort');
    expect(shownItems<int>().first, 0);
    await tapButton(tester, 'Scroll stress (8 s)');
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 16));
    expect(shownItems<int>().first, greaterThan(1000));
    await tapButton(tester, 'Stop');
    await unmountPage(tester);
  });

  testWidgets('a new row count replaces the data, which sorts again', (
    tester,
  ) async {
    await pumpPage(tester, 'stress');
    await tapButton(tester, 'Sort C2 descending');
    expect(find.textContaining('sorted 2 descending: 100000 rows'), findsOne);
    await choose(tester, '100,000', '10,000');
    expect(shownItems<int>(), isNotEmpty);
    expect(shownItems<int>().every((row) => row < 10000), isTrue);
    await tester.tapAt(headerAt(tester, 'Row'));
    await tester.pump();
    await tester.tapAt(headerAt(tester, 'Row'));
    await tester.pump();
    expect(shownItems<int>().first, 9999);
    await unmountPage(tester);
  });
}
