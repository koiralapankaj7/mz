import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table_example/data/employee.dart';

import '../page_test_utils.dart';

void main() {
  testWidgets('cell mode: arrows move, Enter edits, Ctrl+Z undoes', (
    tester,
  ) async {
    await pumpPage(tester, 'keyboard');
    final rows = shownItems<Employee>();
    final first = rows.first;
    final oldCity = first.city;
    await clickCell(tester, first, 'Name');
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(
      find.textContaining('cursor rowKey / column: ${first.id} / city'),
      findsOneWidget,
    );
    await press(tester, LogicalKeyboardKey.enter);
    await typeAndSubmit(tester, 'Lisbon');
    // A write puts in a copy of the employee: read the shown one.
    expect(shownEmployee(first.id).city, 'Lisbon');
    await press(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(shownEmployee(first.id).city, oldCity);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(
      find.textContaining('cursor rowKey / column: ${rows[1].id} / city'),
      findsOneWidget,
    );
    await unmountPage(tester);
  });

  testWidgets('row mode: Enter activates the focused row', (tester) async {
    await pumpPage(tester, 'keyboard');
    await tester.tap(find.text('cells (MzTableNavigation.cells)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('rows (MzTableNavigation.rows)').last);
    await tester.pumpAndSettle();
    final rows = shownItems<Employee>();
    await clickCell(tester, rows.first, 'Name');
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    expect(
      find.textContaining('MzCellActivate row #1 ${rows[1].name}'),
      findsOneWidget,
    );
    await unmountPage(tester);
  });

  testWidgets('a header click sorts the rows', (tester) async {
    await pumpPage(tester, 'keyboard');
    await tester.tapAt(headerAt(tester, 'Name'));
    await tester.pump();
    final names = [for (final e in shownItems<Employee>()) e.name];
    // Texts sort ignoring their letter case.
    expect(
      names,
      [...names]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
    );
    await unmountPage(tester);
  });

  testWidgets('re-bound keys move the focused cell, and the page replaces '
      "the table's copy", (tester) async {
    await pumpPage(tester, 'keyboard');
    await tester.tap(
      find.byKey(const ValueKey('switch-Vim keys (h j k l, g / Shift+G)')),
    );
    await tester.pump();
    final ownCopy = find.byKey(const ValueKey("switch-The page's own copy"));
    await tester.ensureVisible(ownCopy);
    await tester.tap(ownCopy);
    await tester.pump();
    final rows = shownItems<Employee>();
    await clickCell(tester, rows.first, 'Name');
    Finder copied() => find.textContaining('MzCopyIntent: the page copies');
    String focus() => readout('cursor.value.rowKey');
    await press(tester, LogicalKeyboardKey.keyJ);
    await press(tester, LogicalKeyboardKey.keyL);
    expect(focus(), contains('rowKey / column: ${rows[1].id} / department'));
    await press(tester, LogicalKeyboardKey.keyH);
    await press(tester, LogicalKeyboardKey.keyK);
    expect(focus(), contains('rowKey / column: ${rows.first.id} / name'));
    expect(focus(), contains('cursor.value.active (editing): false'));
    await press(tester, LogicalKeyboardKey.keyC, control: true);
    expect(
      find.textContaining('copies ${rows.first.id} / name'),
      findsOneWidget,
    );
    // Off, the table's own actions answer the key: no new entry.
    await tester.tap(ownCopy);
    await tester.pump();
    await clickCell(tester, rows.first, 'Name');
    await press(tester, LogicalKeyboardKey.keyC, control: true);
    expect(copied(), findsOneWidget);
    await unmountPage(tester);
  });
}
