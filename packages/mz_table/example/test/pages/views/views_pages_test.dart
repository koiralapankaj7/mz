import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/table_find.dart';

import '../page_test_utils.dart';

void main() {
  testWidgets('the find page marks the current match', (tester) async {
    await pumpPage(tester, 'find');
    await tester.enterText(find.byKey(const ValueKey('find-field')), 'toronto');
    await tester.pump(const Duration(milliseconds: 300));
    await tapButton(tester, 'next()');
    await tester.pump(const Duration(milliseconds: 300));
    // The first match: Sophie Stroustrup (id 3) in Toronto, marked in the
    // warning colour while it is current.
    final warning = MzTableTokens.of(
      tester.element(find.byKey(const ValueKey('find-field'))),
    ).colors.warning;
    final table = tester.widget<MzTable>(find.byType(MzTable));
    final finder = table.cellMarks! as TableFind<Employee>;
    // Row keys are the data's String keys.
    expect(finder.current?.rowKey, '3');
    expect(finder.current?.columnId, 'city');
    expect(finder.currentMatchStyle.backgroundColor, warning);
    expect(finder.textMarksAt('3', 'city'), [
      const MzTextMark(0, 7, current: true),
    ]);
    expect(find.text('1 of 2'), findsOneWidget);
    // The focused cell is the match's.
    final cursor = table.controller!.cursor.value!;
    expect(cursor.column, 'city');
    expect(cursor.rowKey, '3');
    await unmountPage(tester);
  });

  testWidgets('Enter in the find field steps on and keeps its input', (
    tester,
  ) async {
    await pumpPage(tester, 'find');
    final field = find.byKey(const ValueKey('find-field'));
    await tester.enterText(field, 'toronto');
    await tester.pump(const Duration(milliseconds: 300));
    // The action the field's keyboard sends on Enter.
    final action = TextInputAction.values.byName(
      (tester.testTextInput.setClientArgs!['inputAction'] as String)
          .split('.')
          .last,
    );
    tester.testTextInput.log.clear();
    for (final position in ['1 of 2', '2 of 2']) {
      await tester.testTextInput.receiveAction(action);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(position), findsOneWidget);
    }
    // The connection stays: on the web with semantics on, closing it and
    // opening it again leaves the keyboard on the page, not the field.
    expect(
      tester.testTextInput.log.map((call) => call.method),
      isNot(contains('TextInput.clearClient')),
    );
    await unmountPage(tester);
  });

  testWidgets('a pattern that does not parse says so; one that does finds', (
    tester,
  ) async {
    await pumpPage(tester, 'find');
    final field = find.byKey(const ValueKey('find-field'));
    await tapButton(tester, 'Regular expression');
    await tester.enterText(field, '(');
    await tester.pump();
    expect(find.text('Invalid pattern'), findsOneWidget);
    await tester.enterText(field, r'^\d{3}$');
    await tester.pump();
    expect(find.textContaining('matches'), findsWidgets);
    await unmountPage(tester);
  });

  testWidgets('a named view brings back the columns and the page query', (
    tester,
  ) async {
    await pumpPage(tester, 'saved-views', rowCount: 40);
    await tapButton(tester, 'Reset to declared');
    await tapButton(tester, 'Apply sample changes');
    String json() => readout('view.toJson()');
    final saved = json();
    expect(saved, contains('"grouping"'));
    expect(saved, contains('"salary"'));
    await tapButton(tester, 'Save current as…');
    await tapButton(tester, 'Reset to declared');
    expect(json(), isNot(saved));
    // The table shows the Country column again.
    expect(() => headerAt(tester, 'Country'), returnsNormally);
    await tester.tap(find.byTooltip('Apply'));
    await tester.pump();
    expect(json(), saved);
    // The restored query applies: a senior or lead, with "a", by salary.
    final shown = shownItems<Employee>();
    expect(shown, isNotEmpty);
    expect(
      shown.every((e) => e.level == Level.senior || e.level == Level.lead),
      isTrue,
    );

    // JSON round trip.
    await tapButton(tester, 'Copy current JSON');
    await tapButton(tester, 'Reset to declared');
    await tapButton(tester, 'Restore from JSON');
    expect(json(), saved);
    await tapButton(tester, 'Reset to declared');
    await tapButton(tester, 'Forget stored view');
    await unmountPage(tester);
  });

  testWidgets('the auto-saved view comes back when the page opens again', (
    tester,
  ) async {
    // Wide enough that the table shows the Salary header.
    await pumpPage(tester, 'saved-views', size: const Size(2000, 1000));
    // The view other tests left (the store outlives the page) goes.
    await tapButton(tester, 'Reset to declared');
    await tester.tapAt(headerAt(tester, 'Salary'));
    await tester.pump(const Duration(seconds: 1));
    expect(readout('storage['), contains('"salary","ascending"'));
    await unmountPage(tester);
    await pumpPage(tester, 'saved-views');
    await tester.pump();
    final salaries = [for (final e in shownItems<Employee>()) e.salary];
    for (var i = 1; i < salaries.length; i++) {
      expect(salaries[i - 1] <= salaries[i], isTrue);
    }
    await tapButton(tester, 'Forget stored view');
    await unmountPage(tester);
  });

  testWidgets(
    'find page maintains >= 4.5:1 current-match contrast across Light and Dark '
    'themes and keeps search field wide on 390x844 @ 1.5x',
    (tester) async {
      double contrastRatio(Color a, Color b) {
        final la = a.computeLuminance();
        final lb = b.computeLuminance();
        return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
      }

      final settings = await pumpPage(tester, 'find');
      TableFind<Employee> finder() =>
          tester.widget<MzTable>(find.byType(MzTable)).cellMarks!
              as TableFind<Employee>;

      // Light mode contrast >= 4.5:1.
      final lightStyle = finder().currentMatchStyle;
      expect(
        contrastRatio(lightStyle.color!, lightStyle.backgroundColor!),
        greaterThanOrEqualTo(4.5),
      );

      // Switch to Dark Mode: styles refresh and contrast stays >= 4.5:1.
      settings.themeMode = ThemeMode.dark;
      await tester.pumpAndSettle();
      final darkColors = MzTableTokens.of(
        tester.element(find.byKey(const ValueKey('find-field'))),
      ).colors;
      final darkStyle = finder().currentMatchStyle;
      expect(darkStyle.backgroundColor, darkColors.warning);
      expect(darkStyle.backgroundColor, isNot(lightStyle.backgroundColor));
      expect(
        contrastRatio(darkStyle.color!, darkStyle.backgroundColor!),
        greaterThanOrEqualTo(4.5),
      );
      expect(tester.takeException(), isNull);
      await unmountPage(tester);

      // Mobile 390x844 @ 1.5x: search field keeps generous width with no
      // overflow.
      final mobileSettings = await pumpPage(
        tester,
        'find',
        size: const Size(390, 844),
      );
      mobileSettings.textScale = 1.5;
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('find-field'))).width,
        greaterThanOrEqualTo(280),
      );
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    },
  );
}
