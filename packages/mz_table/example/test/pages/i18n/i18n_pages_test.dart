import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
// The rebuilt table's rows, as mz_table's own tests read them.
// ignore: implementation_imports
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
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

void main() {
  testWidgets('the table strings follow the chosen language', (tester) async {
    await pumpPage(tester, 'localization');
    // Name: a column the page's controls do not cover.
    await _rightClick(tester, headerAt(tester, 'Name'));
    expect(find.text('Aufsteigend sortieren'), findsOneWidget);
    expect(find.text('Nach Name gruppieren'), findsOneWidget);
    await tester.tap(find.text('Absteigend sortieren'));
    await tester.pumpAndSettle();
    final names = [for (final e in shownItems<Employee>()) e.name];
    expect(names.length, greaterThan(1));
    expect(names.first.compareTo(names[1]), greaterThanOrEqualTo(0));

    final row = shownItems<Employee>()[1];
    await clickCell(tester, row, 'Name');
    await _rightClick(tester, cellAt(tester, row, 'Name'));
    expect(find.text('Kopieren'), findsOneWidget);
    expect(find.text('Zeile kopieren'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.textContaining(' von 20'), findsWidgets);

    await choose(tester, 'Deutsch', 'Français');
    await _rightClick(tester, headerAt(tester, 'Name'));
    expect(find.text('Tri croissant'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('right-to-left mirrors the pins; the rows switch to a tree', (
    tester,
  ) async {
    await pumpPage(tester, 'rtl');
    double x(String title) => headerAt(tester, title).dx;
    expect(x('ID'), greaterThan(x('Department')));
    expect(x('Rating'), lessThan(x('Department')));
    await choose(tester, 'Right to left', 'Left to right');
    expect(x('ID'), lessThan(x('Department')));

    await choose(tester, 'Group rows (by department)', 'Org chart tree');
    final roots = shownItems<Employee>();
    await tapButton(tester, 'Expand all trees');
    await tester.pumpAndSettle();
    expect(shownItems<Employee>().length, greaterThan(roots.length));
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('the read-out follows the words, the sort and the cursor', (
    tester,
  ) async {
    await pumpPage(tester, 'accessibility');
    expect(readout('Table: '), contains('Row 3: '));
    await choose(tester, 'From MzTableLocalizations', 'Custom: terse');
    expect(readout('Table: '), contains('Table: "20 by'));
    expect(readout('Table: '), contains('Row 3: "r3"'));
    await tapButton(tester, 'Sort Name');
    expect(readout('Table: '), contains('value "up"'));

    await clickCell(tester, shownItems<Employee>()[1], 'Name');
    await tester.pump();
    expect(readout('Table: '), contains('Cursor announcement (iOS): '));
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('resizable header cells say their width', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpPage(tester, 'accessibility');
    // Resizable columns: each header cell reads its width.
    expect(find.semantics.byValue(RegExp('pixels wide')), findsWidgets);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
    semantics.dispose();
  });

  group('the accessibility page shows its live regions', () {
    MzTable table(WidgetTester tester) =>
        tester.widget<MzTable>(find.byType(MzTable));

    /// The live regions that read [text].
    FinderBase<SemanticsNode> live(String text) => find.semantics.byPredicate(
      (n) =>
          n.getSemanticsData().flagsCollection.isLiveRegion &&
          '${n.label} ${n.value}'.contains(text),
    );

    testWidgets('select all selects every row', (tester) async {
      await pumpPage(tester, 'accessibility');
      final rows = shownItems<Employee>();
      await clickCell(tester, rows.first, 'Name');
      await press(tester, LogicalKeyboardKey.keyA, control: true);
      final selected = table(tester).selection!.selected!;
      expect(rows.every((e) => selected.contains('${e.id}')), isTrue);
      expect(readout('Select all'), contains('"20 selected"'));
      await unmountPage(tester);
    });

    testWidgets('a group row folds', (tester) async {
      await pumpPage(tester, 'accessibility');
      final grouped = find.byKey(const ValueKey('switch-Group by department'));
      await tester.ensureVisible(grouped);
      await tester.tap(grouped);
      await tester.pump();
      final first = shownItems<Employee>().first;
      // Up from the first data row: its group row holds the focus; Enter
      // folds it (and announces it).
      await clickCell(tester, first, 'Name');
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.enter);
      expect(
        shownItems<Employee>().any((e) => e.department == first.department),
        isFalse,
      );
      await unmountPage(tester);
    });

    testWidgets("an editor's error is a live region", (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPage(tester, 'accessibility');
      final first = shownItems<Employee>().first;
      // The first row (ungrouped, rows are items) opens its Name editor.
      table(tester).controller!.cursor.value = MzCellPosition(
        row: 0,
        rowKey: '${first.id}',
        column: 'name',
        active: true,
      );
      await tester.pump();
      await tester.pump();
      await typeAndSubmit(tester, '');
      expect(
        readout('Editor error'),
        contains('Editor error (live region): "Name is required"'),
      );
      expect(live('Name is required'), findsOne);
      await unmountPage(tester);
      handle.dispose();
    });

    testWidgets("the pager's range is a live region", (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPage(tester, 'accessibility');
      expect(live('1–10 of 20'), findsOne);
      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      expect(live('11–20 of 20'), findsOne);
      // The page's first row is at the top of the rows (revealCell's
      // alignment 0), under the header and the filter row.
      await tester.pumpAndSettle();
      final filterRow = tester.getRect(
        find
            .byElementPredicate(
              (e) => switch (e.renderObject) {
                final RenderMzTableRow row => row.role == MzTableRowRole.filter,
                _ => false,
              },
            )
            .first,
      );
      final rows = {for (final (index, rect) in bodyRows()) index: rect};
      expect(rows[10]!.top, moreOrLessEquals(filterRow.bottom));
      expect(readout('Pager range'), contains('"11–20 of 20"'));
      await unmountPage(tester);
      handle.dispose();
    });
  });
}
