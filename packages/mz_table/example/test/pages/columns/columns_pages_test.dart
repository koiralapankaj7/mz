// Each columns page under the pointer and the keys (exercisePage), the
// first test of the folder; gallery_test opens every page too. Then the
// column reorder page: a header drag the page applies or ignores, and
// the order and visibility it sets in code.

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import '../page_test_utils.dart';

void main() {
  for (final id in [
    'column-widths',
    'column-reorder',
    'typed-columns',
    'column-groups',
    'section-columns',
    'header-hooks',
  ]) {
    testWidgets(
      '$id takes a click and the arrow keys',
      (tester) => exercisePage(tester, id),
    );
  }

  String order() => readout('columns:').split('\n')[1].trim();

  Future<void> dragHeader(WidgetTester tester, String from, String to) async {
    final gesture = await tester.startGesture(
      headerAt(tester, from),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    final target = headerAt(tester, to) + const Offset(30, 0);
    for (var i = 1; i <= 8; i++) {
      await gesture.moveTo(Offset.lerp(headerAt(tester, from), target, i / 8)!);
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('a header drag moves a column; ignored, it goes back', (
    tester,
  ) async {
    await pumpPage(tester, 'column-reorder');
    const start =
        'id, name, department, level, city, salary, bonus, '
        'rating, active';
    expect(order(), start);
    await dragHeader(tester, 'Department', 'Level');
    expect(order(), startsWith('id, name, level, department, city'));
    await choose(
      tester,
      'Apply the End (event.applyTo)',
      'Log and ignore the End (it snaps back)',
    );
    await dragHeader(tester, 'City', 'Rating');
    expect(order(), startsWith('id, name, level, department, city'));
    expect(find.textContaining('ignored: city snaps back'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('the order and visibility set in code reach the table', (
    tester,
  ) async {
    await pumpPage(tester, 'column-reorder');
    await tapButton(tester, 'Pay first');
    expect(order(), startsWith('salary, bonus, rating'));
    await tapButton(tester, 'Reset order');
    expect(order(), startsWith('id, name'));
    await tapButton(tester, 'Hide pay');
    expect(readout('hidden:'), contains('hidden: salary, bonus'));
    await tapButton(tester, 'Show all');
    expect(readout('hidden:'), contains('hidden: -'));
    await unmountPage(tester);
  });
}
