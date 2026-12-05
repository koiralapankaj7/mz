// The header hooks page on the rebuilt table: the partsBuilder hooks (an
// icon label, the cell wrapper, the page's sort icon, its arrangement)
// keep the header's sort tap; the label styles follow the sort, the
// filter, the mouse and the keyboard; the external sort source takes the
// header's taps and leaves the rows' sort alone.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/pages/columns/header_hooks_page.dart';

import '../page_test_utils.dart';

IndexTableData<Employee> _data(WidgetTester tester) =>
    (tester.state(find.byType(HeaderHooksPage)) as EmployeeTableData).data;

Future<void> _switch(WidgetTester tester, String label) async {
  final control = find.byKey(ValueKey('switch-$label'));
  await tester.ensureVisible(control);
  await tester.tap(control);
  await tester.pump();
}

/// The style the label [title] shows in: a header cell from its parts
/// is a widget, whose text is the label's.
TextStyle? _labelStyle(WidgetTester tester, String title) => tester
    .widget<RichText>(
      find.descendant(of: header(title), matching: find.byType(RichText)),
    )
    .text
    .style;

void main() {
  testWidgets('the hooks build every cell from its parts and a tap still '
      'sorts', (tester) async {
    await pumpPage(tester, 'header-hooks');
    final data = _data(tester);
    // Icon labels and the wrapper are on: every cell is the page's widget.
    expect(find.byIcon(Icons.badge_outlined), findsOneWidget);
    expect(find.byTooltip('header cell wrapper: name'), findsOneWidget);
    expect(find.text('Pay · 2 columns'), findsOneWidget);
    await tester.tap(header('Name'));
    await tester.pump();
    expect(data.sortKeys, const [MzSortKey('name')]);
    expect(find.byIcon(Icons.arrow_upward), findsOneWidget);

    // The page's sort icon replaces the theme's.
    await _switch(tester, 'Custom sort icon');
    expect(find.byIcon(Icons.arrow_circle_up), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward), findsNothing);
    await tester.tap(header('Name'));
    await tester.pump();
    expect(data.sortKeys, const [MzSortKey('name', MzSortOrder.descending)]);
    expect(find.byIcon(Icons.arrow_circle_down), findsOneWidget);

    // The page's arrangement: a sort badge, the menu buttons shown.
    await _switch(tester, 'Parts builder');
    expect(find.text('↓'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsWidgets);
    expect(find.byIcon(Icons.badge_outlined), findsOneWidget);

    // Without the hooks the header paints its labels again.
    for (final label in [
      'Icon labels',
      'Header cell wrapper',
      'Custom sort icon',
      'Parts builder',
    ]) {
      await _switch(tester, label);
    }
    expect(find.byIcon(Icons.badge_outlined), findsNothing);
    expect(find.byTooltip('header cell wrapper: name'), findsNothing);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('the label styles follow the sort, the filter, the mouse and '
      'the keyboard', (tester) async {
    await pumpPage(tester, 'header-hooks');
    final colors = MzTableTokens.of(tester.element(header('Name'))).colors;
    expect(_labelStyle(tester, 'Name')?.fontWeight, isNot(FontWeight.w700));
    await tester.tap(header('Name'));
    await tester.pump();
    expect(_labelStyle(tester, 'Name')?.fontWeight, FontWeight.w700);

    // The filtered label, and the icon label's tint.
    Icon star() => tester.widget<Icon>(find.byIcon(Icons.star_outline));
    expect(star().color, colors.primary);
    await tapButton(tester, 'Filter rating >= 4');
    expect(_labelStyle(tester, 'Rating')?.fontStyle, FontStyle.italic);
    expect(star().color, colors.warning);
    await tapButton(tester, 'Clear filter');
    expect(_labelStyle(tester, 'Rating')?.fontStyle, isNot(FontStyle.italic));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(headerAt(tester, 'Department'));
    await tester.pump();
    expect(
      _labelStyle(tester, 'Department')?.decoration,
      TextDecoration.underline,
    );
    expect(
      _labelStyle(tester, 'Name')?.decoration,
      isNot(TextDecoration.underline),
    );
    await mouse.moveTo(Offset.zero);
    await tester.pump();

    // The keyboard: Up from a cell onto the header focuses its cell.
    await clickCell(tester, shownItems<Employee>().first, 'Department');
    expect(_labelStyle(tester, 'Department')?.color, isNot(colors.focus));
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(_labelStyle(tester, 'Department')?.color, colors.focus);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(_labelStyle(tester, 'Department')?.color, isNot(colors.focus));
    expect(_labelStyle(tester, 'Level')?.color, colors.focus);
    await unmountPage(tester);
  });

  testWidgets('the external sort source takes the header taps', (tester) async {
    await pumpPage(tester, 'header-hooks');
    final data = _data(tester);
    await _switch(tester, 'Header shows page sort');
    await tester.tap(header('Name'));
    await tester.pump();
    expect(data.sortKeys, isEmpty);
    expect(readout('page sort:'), contains('page sort: name ascending'));
    await tapButton(tester, 'Salary desc');
    expect(readout('page sort:'), contains('page sort: salary descending'));
    expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
    expect(data.sortKeys, isEmpty);
    await unmountPage(tester);
  });
}
