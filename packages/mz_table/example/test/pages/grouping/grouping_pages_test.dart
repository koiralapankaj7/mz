import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';

import '../page_test_utils.dart';

/// Taps the group row just above the first data row on screen.
Future<void> _tapFirstGroup(WidgetTester tester) async {
  final first = tester.getRect(rowOf(shownItems<Employee>().first));
  await tester.tapAt(Offset(first.left + 60, first.top - 8));
  await tester.pump();
}

void main() {
  testWidgets('groups by department, collapses a group, pages a group', (
    tester,
  ) async {
    await pumpPage(tester, 'grouping', rowCount: 30);
    final shown = shownItems<Employee>();
    final first = shown.first.department;
    // Grouped: each department's rows are together.
    final seen = <String>[];
    for (final e in shown) {
      if (seen.isEmpty || seen.last != e.department) seen.add(e.department);
    }
    expect(seen.toSet().length, seen.length);

    await _tapFirstGroup(tester);
    expect(shownItems<Employee>().any((e) => e.department == first), isFalse);
    await tapButton(tester, 'Expand all');
    expect(shownItems<Employee>().first.department, first);

    await tester.tap(find.text('all').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('2').last);
    await tester.pumpAndSettle();
    expect(
      shownItems<Employee>().where((e) => e.department == first).length,
      2,
    );
    await tester.tap(find.text('Load 2 more').first);
    await tester.pump();
    final count = shownItems<Employee>()
        .where((e) => e.department == first)
        .length;
    expect(count, greaterThan(2));
    expect(count, lessThanOrEqualTo(4));
    await unmountPage(tester);
  });

  testWidgets('the group panel shows and edits the grouping', (tester) async {
    await pumpPage(tester, 'group-panel');
    await tapButton(tester, 'Group by department');
    expect(
      find.textContaining('onGroupingChanged([department])'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(MzTableGroupPanel),
        matching: find.text('Department'),
      ),
      findsOneWidget,
    );
    await tapButton(tester, 'Group by level first');
    expect(
      find.textContaining('groupedColumns: [level, department]'),
      findsOneWidget,
    );
    await tapButton(tester, 'Ungroup all');
    expect(find.textContaining('groupedColumns: []'), findsOneWidget);

    // A header dragged up onto the panel groups by its column (a mouse
    // drags at once; a finger holds first).
    final panel = tester.getCenter(find.byType(MzTableGroupPanel));
    final gesture = await tester.startGesture(
      headerAt(tester, 'City'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 50));
    for (var i = 1; i <= 10; i++) {
      final from = headerAt(tester, 'City');
      await gesture.moveTo(Offset.lerp(from, panel, i / 10)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.textContaining('onGroupingChanged([city])'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('the group panel page selects and collapses its grouped '
      'rows through TableData', (tester) async {
    await pumpPage(tester, 'group-panel');
    await tapButton(tester, 'Group by department');
    final first = shownItems<Employee>().first;
    await tester.tapAt(checkboxOf(tester, first));
    await tester.pump();
    expect(find.textContaining('selected: 1 rows'), findsOneWidget);
    final department = first.department;
    await _tapFirstGroup(tester);
    expect(
      shownItems<Employee>().where((e) => e.department == department),
      isEmpty,
      reason: 'the group collapsed',
    );
    expect(find.textContaining('selected: 1 rows'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('the budget statement groups accounts and turns its parts '
      'on and off', (tester) async {
    await pumpPage(tester, 'budget-statement');
    expect(groupRows, findsWidgets);
    for (final label in [
      'Row numbers',
      'Budget and variance',
      'Group by category',
      'Grand-totals footer',
      'Tint pinned columns',
      'Highlight the hovered column',
    ]) {
      await tapButton(tester, label);
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    await unmountPage(tester);
  });

  testWidgets(
    'budget statement negative amount color uses theme error token in Light '
    'and Dark modes',
    (tester) async {
      final settings = await pumpPage(tester, 'budget-statement');
      Color? negativeColor() {
        final table = tester.widget<MzTable>(find.byType(MzTable));
        final totalCol = MzColumnPlan(table.columns).allLeaves
            .firstWhere((c) => c.id == 'total');
        for (var i = 0; i < table.delegate.rowCount; i++) {
          final style = totalCol.cellFormat?.call(i);
          if (style != null) {
            return style.textStyle!.resolve(MzTableStates.none)!.color;
          }
        }
        return null;
      }

      final lightError = MzTableTokens.of(tester.element(find.byType(MzTable)))
          .colors
          .error;
      expect(negativeColor(), lightError);

      settings.themeMode = ThemeMode.dark;
      await tester.pumpAndSettle();
      final darkError = MzTableTokens.of(tester.element(find.byType(MzTable)))
          .colors
          .error;
      expect(darkError, isNot(lightError));
      expect(negativeColor(), darkError);
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    },
  );
}
