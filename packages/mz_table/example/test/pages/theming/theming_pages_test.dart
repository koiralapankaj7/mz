// Each theming page under the pointer and the keys (exercisePage), the
// first test of the folder; gallery_test opens every page too.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../page_test_utils.dart';

void main() {
  for (final id in [
    'theme-tokens',
    'table-theme',
    'density',
    'dark-mode',
    'slots',
  ]) {
    testWidgets(
      '$id takes a click and the arrow keys',
      (tester) => exercisePage(tester, id),
    );
  }
  slotsTests();
}

void slotsTests() {
  testWidgets("the slots page's column menu, chooser and context menu are "
      'its own, and the Material ones come back when switched off', (
    tester,
  ) async {
    await pumpPage(tester, 'slots');
    Future<void> rightClick(Offset at) async {
      await tester.tapAt(
        at,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
    }

    // The column menu card: a glyph per entry.
    await rightClick(headerAt(tester, 'Department'));
    expect(find.byIcon(Icons.north), findsOneWidget);
    await tester.tap(find.text('Sort descending').last);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.north), findsNothing);

    // The chooser from code: the chip wall; a chip hides its column.
    await tapButton(tester, 'Column chooser');
    await tester.pumpAndSettle();
    final email = find.widgetWithText(FilterChip, 'Email');
    expect(email, findsOneWidget);
    await tester.tap(email);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(email).selected, isFalse);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(FilterChip), findsNothing);

    // The row context menu: the page's heading.
    await rightClick(tester.getCenter(find.byType(MzTable)));
    expect(find.text('ROW ACTIONS'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // All Material: the menu has no glyphs, the chooser no chips.
    await tapButton(tester, 'All Material');
    await rightClick(headerAt(tester, 'Department'));
    expect(find.text('Sort ascending'), findsOneWidget);
    expect(find.byIcon(Icons.north), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tapButton(tester, 'Column chooser');
    await tester.pumpAndSettle();
    expect(find.byType(FilterChip), findsNothing);
    expect(find.text('Email'), findsWidgets);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });
}
