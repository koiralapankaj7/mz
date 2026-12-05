import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';

import '../page_test_utils.dart';

/// Right-clicks [at] and lets the menu open.
Future<void> _rightClick(WidgetTester tester, Offset at) async {
  await tester.tapAt(
    at,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

/// Taps the menu entry [label] and lets the menu close.
Future<void> _choose(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the column menu sorts, groups, hides and runs its own '
      'entries; the layout methods work from code', (tester) async {
    // Wide enough that the table shows the Salary header.
    await pumpPage(tester, 'column-menu', size: const Size(2000, 1000));
    await _rightClick(tester, headerAt(tester, 'Salary'));
    await _choose(tester, 'Sort descending');
    final salaries = [for (final e in shownItems<Employee>()) e.salary];
    for (var i = 1; i < salaries.length; i++) {
      expect(salaries[i - 1] >= salaries[i], isTrue);
    }
    expect(find.textContaining('onSort: Salary descending'), findsOneWidget);

    await _rightClick(tester, headerAt(tester, 'Department'));
    await _choose(tester, 'Group by Department');
    expect(find.textContaining('groupedColumns: Department'), findsOneWidget);

    await _rightClick(tester, headerAt(tester, 'City'));
    await _choose(tester, 'Log "City"');
    expect(find.textContaining('custom entry: City'), findsOneWidget);
    await _rightClick(tester, headerAt(tester, 'City'));
    await _choose(tester, 'Hide column');
    expect(find.textContaining('hidden: City'), findsWidgets);

    await tapButton(tester, 'Freeze up to column');
    // Fitting every column is the menu's (the controller fits nothing).
    await _rightClick(tester, headerAt(tester, 'Salary'));
    await _choose(tester, 'Auto-fit all columns');
    await tapButton(tester, 'Reset everything');
    expect(find.textContaining('hidden: none'), findsWidgets);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('the column panel groups through the table and hides columns', (
    tester,
  ) async {
    await pumpPage(tester, 'column-panel');
    final panel = find.byType(MzColumnPanel);
    await tester.tap(
      find.descendant(
        of: panel,
        matching: find.byTooltip('Group by Department'),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Department  pin:- grouped'), findsOneWidget);
    expect(
      find.descendant(
        of: panel,
        matching: find.byTooltip('Ungroup Department'),
      ),
      findsOneWidget,
    );
    await tapButton(tester, 'Reset columns');
    expect(find.textContaining('grouped'), findsNothing);
    await unmountPage(tester);
  });

  testWidgets('the row context menu pins, deletes and undoes', (tester) async {
    await pumpPage(tester, 'context-menu');
    final shown = shownItems<Employee>();
    final third = shown[2];
    await _rightClick(tester, tester.getCenter(rowOf(third)));
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Archive (no permission)'), findsOneWidget);
    await _choose(tester, 'Pin to top');
    expect(shownItems<Employee>().first, third);

    final second = shownItems<Employee>()[1];
    await _rightClick(tester, tester.getCenter(rowOf(second)));
    await _choose(tester, 'Delete row');
    expect(shownItems<Employee>(), isNot(contains(second)));
    await tester.tap(find.byType(MzTable));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(shownItems<Employee>(), contains(second));
    await unmountPage(tester);
  });

  testWidgets("the row context menu's Copy copies the selected rows, with "
      'the headers when asked', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpPage(tester, 'context-menu');
    final second = shownItems<Employee>()[1];
    await clickCell(tester, second, 'Name');
    await _rightClick(tester, cellAt(tester, second, 'Name'));
    await _choose(tester, 'Copy');
    expect(copied, isNotNull);
    expect(copied!.split('\n').where((l) => l.isNotEmpty), hasLength(1));
    expect(copied, contains(second.name));

    final headers = find.byKey(const ValueKey('switch-Copy with headers'));
    await tester.ensureVisible(headers);
    await tester.tap(headers);
    await tester.pump();
    await _rightClick(tester, cellAt(tester, second, 'Name'));
    await _choose(tester, 'Copy');
    final lines = copied!.split('\n').where((l) => l.isNotEmpty).toList();
    expect(lines, hasLength(2));
    expect(lines.first, contains('Name'));
    expect(lines.last, contains(second.name));
    await unmountPage(tester);
  });

  testWidgets("the row context menu shows its sections in the table's own "
      'menu', (tester) async {
    await pumpPage(tester, 'context-menu');
    await tester.tap(
      find.byKey(const ValueKey('switch-Sections (MzTableContextMenu)')),
    );
    await tester.pump();
    final third = shownItems<Employee>()[2];
    await _rightClick(tester, tester.getCenter(rowOf(third)));
    expect(find.byType(MzTableContextMenu), findsOneWidget);
    expect(find.byType(MzTableMaterialContextMenu), findsNothing);
    expect(find.text('Copy'), findsOneWidget);
    await _choose(tester, 'Pin to top');
    expect(shownItems<Employee>().first, third);
    await unmountPage(tester);
  });

  testWidgets('the column menu page adds entries and freezes columns', (
    tester,
  ) async {
    await pumpPage(tester, 'column-menu');
    await _rightClick(tester, headerAt(tester, 'Department'));
    expect(find.text('Log "Department"'), findsOneWidget);
    await _choose(tester, 'Pin up to here');
    final table = tester.widget<MzTable>(find.byType(MzTable));
    final plan = MzColumnPlan(table.columns);
    expect(plan.pinOf(plan.columnById('department')!), MzColumnPin.leading);
    final freeze = find.byKey(const ValueKey('switch-Freeze entries'));
    await tester.ensureVisible(freeze);
    await tester.tap(freeze);
    await tester.pump();
    await _rightClick(tester, headerAt(tester, 'Department'));
    expect(find.text('Unpin leading columns'), findsNothing);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });
}
