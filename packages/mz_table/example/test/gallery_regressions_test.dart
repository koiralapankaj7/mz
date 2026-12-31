import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';
import 'package:mz_table_example/pages/theming/demo_slots.dart';
import 'package:mz_table_example/pages/theming/table_theme_spec.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

import 'pages/page_test_utils.dart';

void main() {
  group('P0 #1: IndexTableData._DataRows bounds and itemIndexOf', () {
    test(
      'itemAt returns null for out-of-range indices instead of throwing',
      () {
        final data = IndexTableData<Employee>(
          items: EmployeeData.generate(5),
          keyOf: (e) => '${e.id}',
        );
        addTearDown(data.dispose);
        final rows = data.rows as ItemRows<Employee>;
        expect(rows.itemAt(-1), isNull);
        expect(rows.itemAt(5), isNull);
        expect(rows.itemAt(100), isNull);
        expect(rows.itemAt(0), isNotNull);
      },
    );

    test('itemIndexOf skips group headers and extra rows', () {
      final items = EmployeeData.generate(6);
      final data = IndexTableData<Employee>(
        items: items,
        keyOf: (e) => '${e.id}',
        values: {'department': (e) => e.department},
        groupBy: const ['department'],
      );
      addTearDown(data.dispose);

      final grouped = data.rows;
      var expected = 0;
      for (var i = 0; i < grouped.rowCount; i++) {
        if (grouped.rowKindAt(i).isRow) {
          expect(grouped.itemIndexOf(i), expected);
          expected++;
        }
      }
      expect(expected, items.length);

      final withExtras = data.rowsWith(
        ExtraRows<Employee>(
          leading: const ['banner'],
          trailing: const ['footer'],
          builder: (_, _) => const SizedBox.shrink(),
        ),
      );
      var extraExpected = 0;
      for (var i = 0; i < withExtras.rowCount; i++) {
        if (withExtras.rowKindAt(i).isRow) {
          expect(withExtras.itemIndexOf(i), extraExpected);
          extraExpected++;
        }
      }
      expect(extraExpected, items.length);
    });
  });

  group('P0 #2: SavedViewsPage scroll restore, auto-save and bad JSON', () {
    testWidgets('restoring a saved view with scroll offset does not throw '
        'LateInitializationError and bad JSON schema shows error', (
      tester,
    ) async {
      await pumpPage(tester, 'saved-views', rowCount: 60);
      await tapButton(tester, 'Reset to declared');
      await tapButton(tester, 'Forget stored view');

      // Enable scroll position persistence and save.
      final scrollSwitch = find.byKey(const ValueKey('switch-Scroll position'));
      await tester.ensureVisible(scrollSwitch);
      await tester.tap(scrollSwitch);
      await tester.pump();
      await tapButton(tester, 'Save now');
      await tester.pump();
      expect(readout('storage['), contains('"scroll":'));

      // Re-open the page: must initialize _vertical before _apply.
      await unmountPage(tester);
      await pumpPage(tester, 'saved-views', rowCount: 60);
      expect(tester.takeException(), isNull);

      // Bad JSON schema (valid JSON, wrong field types) must not throw.
      final jsonField = find.byKey(const ValueKey('view-json'));
      await tester.ensureVisible(jsonField);
      await tester.enterText(jsonField, '{"query": {"sort": "bad"}}');
      await tester.pump();
      await tapButton(tester, 'Restore from JSON');
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Invalid saved view'), findsOneWidget);

      await tapButton(tester, 'Forget stored view');
      await unmountPage(tester);
    });
  });

  group('P0 #3: HighlightRulesPage validation and dark mode colors', () {
    testWidgets(
      'top N % validation rejects 0 and > 100 and dark mode adapts Inactive',
      (tester) async {
        final settings = await pumpPage(
          tester,
          'highlight-rules',
          rowCount: 30,
        );

        // Edit "Joined this year" -> Fill dropdown must show "amber".
        final joinedRow = find.ancestor(
          of: find.text('Joined this year'),
          matching: find.byType(ListTile),
        );
        final editButton = find.descendant(
          of: joinedRow,
          matching: find.byTooltip('Edit'),
        );
        await tester.ensureVisible(editButton);
        await tester.tap(editButton);
        await tester.pumpAndSettle();
        expect(find.text('amber'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Edit "Top 10 % salary" and enter 150 -> rejected with error.
        final topRow = find.ancestor(
          of: find.text('Top 10 % salary'),
          matching: find.byType(ListTile),
        );
        final topEdit = find.descendant(
          of: topRow,
          matching: find.byTooltip('Edit'),
        );
        await tester.ensureVisible(topEdit);
        await tester.tap(topEdit);
        await tester.pumpAndSettle();

        final valueField = find.widgetWithText(
          TextField,
          'Value (number, text or date)',
        );
        await tester.enterText(valueField, '150');
        await tester.tap(find.byKey(const ValueKey('rule-save')));
        await tester.pump();
        expect(
          find.text('Enter a percentage between 1 and 100'),
          findsOneWidget,
        );

        await tester.enterText(valueField, '0');
        await tester.tap(find.byKey(const ValueKey('rule-save')));
        await tester.pump();
        expect(
          find.text('Enter a percentage between 1 and 100'),
          findsOneWidget,
        );

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Switch to Dark Mode: Inactive text resolves against dark onSurface.
        final lightTable = tester.widget<MzTable>(find.byType(MzTable));
        final inactive = shownItems<Employee>().firstWhere((e) => !e.active);
        final lightColor = lightTable.cellMarks!
            .formatAt('${inactive.id}', 'name')!
            .textStyle!
            .resolve(MzTableStates.none)!
            .color!;

        settings.themeMode = ThemeMode.dark;
        await tester.pumpAndSettle();

        final darkTable = tester.widget<MzTable>(find.byType(MzTable));
        final darkColor = darkTable.cellMarks!
            .formatAt('${inactive.id}', 'name')!
            .textStyle!
            .resolve(MzTableStates.none)!
            .color!;
        expect(darkColor, isNot(lightColor));
        expect(darkColor.computeLuminance(), greaterThan(0.5));
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );
  });

  group('P0 #4: Level Undo and multi-range batch clear', () {
    test(
      'editing Level and calling undo restores original Level without crash',
      () async {
        final items = EmployeeData.generate(5);
        late IndexTableData<Employee> data;
        final factory = EmployeeColumns(
          item: (row) => data.itemAt(row),
          colors: MzTableColors.neutral,
          editable: true,
        );
        data = IndexTableData<Employee>(
          items: items,
          keyOf: (e) => '${e.id}',
          copy: (e) => e.copy(),
          columns: [factory.id(), factory.level()],
        );
        addTearDown(data.dispose);

        final before = data.itemAt(0)!.level;
        final next = before == Level.principal ? Level.junior : Level.principal;
        data.write(data.itemAt(0)!, 'level', next);
        expect(data.itemAt(0)!.level, next);

        await data.edits.undo();
        expect(data.itemAt(0)!.level, before);

        await data.edits.redo();
        expect(data.itemAt(0)!.level, next);
      },
    );

    testWidgets('ClipboardPage multi-range clear creates a single undo step', (
      tester,
    ) async {
      await pumpPage(tester, 'clipboard', rowCount: 10);
      final table = tester.widget<MzTable>(find.byType(MzTable));
      final before0 = shownItems<Employee>()[0].city;
      final before1 = shownItems<Employee>()[1].city;

      table.clipboard!.onClear!(
        const MzCellClear(
          [MzCellRange.cell(0, 'city'), MzCellRange.cell(1, 'city')],
          cells: [
            (0, ['city']),
            (1, ['city']),
          ],
        ),
      );
      await tester.pump();
      expect(shownItems<Employee>()[0].city, '');
      expect(shownItems<Employee>()[1].city, '');

      final undoButton = find.widgetWithText(OutlinedButton, 'Undo');
      await tester.ensureVisible(undoButton);
      await tester.tap(undoButton);
      await tester.pumpAndSettle();
      expect(shownItems<Employee>()[0].city, before0);
      expect(shownItems<Employee>()[1].city, before1);
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    });
  });

  group('P1 shell, showcase and gallery fixes', () {
    testWidgets('GalleryPage switches to scrollable layout at 2x text scale', (
      tester,
    ) async {
      final settings = await pumpPage(
        tester,
        'quick-start',
        size: const Size(1440, 900),
      );
      settings.textScale = 2.0;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byType(MzTable));
      await tester.pumpAndSettle();
      expect(shownItems<Employee>(), isNotEmpty);
      await unmountPage(tester);
    });

    testWidgets(
      'Escape exits full screen even when focus was in gallery-search',
      (tester) async {
        await pumpPage(tester, 'quick-start');
        // Focus the nav search field before toggling full screen.
        await tester.tap(find.byKey(const ValueKey('gallery-search')));
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('gallery-fullscreen')));
        await tester.pumpAndSettle();
        expect(find.byType(AppBar), findsNothing);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(AppBar), findsOneWidget);
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );

    testWidgets(
      'ShowcaseSelectionBar does not overflow at 390px mobile width',
      (tester) async {
        tester.view
          ..physicalSize = const Size(390, 844)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ShowcaseTheme(
                child: ShowcaseSelectionBar(
                  count: 5,
                  showClear: true,
                  onClear: () {},
                  icons: const {
                    'Submit': Icons.check,
                    'Approve': Icons.thumb_up_outlined,
                    'Reject': Icons.thumb_down_outlined,
                  },
                  actions: {'Submit': () {}, 'Approve': () {}, 'Reject': () {}},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CrewHoursPage renders at 390x844 mobile width without overflow',
      (tester) async {
        await pumpPage(tester, 'crew-hours', size: const Size(390, 844));
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );

    testWidgets(
      'CrewHoursPage renders in dark RTL at 1.25x text scale without overflow',
      (tester) async {
        final settings = await pumpPage(tester, 'crew-hours');
        settings
          ..themeMode = ThemeMode.dark
          ..direction = TextDirection.rtl
          ..textScale = 1.25;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );

    testWidgets('MeetingAgendaPage fixes Responsibility column title typo', (
      tester,
    ) async {
      await pumpPage(tester, 'meeting-agenda');
      final table = tester.widget<MzTable>(find.byType(MzTable));
      final titles = [for (final c in mzLeaves(table.columns)) c.title];
      expect(titles, contains('Responsibility'));
      expect(titles, isNot(contains('Responsiblity')));
      await unmountPage(tester);
    });

    testWidgets('RtlPage search filters tree mode and syncs on mode switch', (
      tester,
    ) async {
      await pumpPage(tester, 'rtl', rowCount: 30);
      final search = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Search',
      );
      await tester.enterText(search, 'Ada');
      await tester.pump();
      final groupedCount = shownItems<Employee>().length;

      // Switch to Org chart tree: search must still filter the tree.
      await tester.tap(find.text('Group rows (by department)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Org chart tree').last);
      await tester.pumpAndSettle();
      final treeCount = shownItems<Employee>().length;
      expect(groupedCount, lessThan(30));
      expect(treeCount, lessThan(30));
      expect(treeCount, greaterThan(0));
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    });

    testWidgets('GesturesPage Clear selection resets cell range readout', (
      tester,
    ) async {
      await pumpPage(tester, 'gestures', rowCount: 15);
      final cellSwitch = find.byKey(
        const ValueKey('switch-Select cell on tap'),
      );
      await tester.ensureVisible(cellSwitch);
      await tester.tap(cellSwitch);
      await tester.pump();

      await clickCell(tester, shownItems<Employee>().first, 'Name');
      expect(find.textContaining('selected cell ranges: 1'), findsOneWidget);

      await tapButton(tester, 'Clear selection');
      expect(find.textContaining('selected cell ranges: 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    });

    testWidgets(
      'PlaygroundPage does not span City over Salary when Location collapses',
      (tester) async {
        await pumpPage(tester, 'playground');
        final before = tester.widget<MzTable>(find.byType(MzTable));
        final remoteIndex = shownItems<Employee>().indexWhere((e) => e.remote);
        final cityCol = mzLeaves(before.columns)
            .firstWhere((c) => c.id == 'city');
        expect(before.mergedCells!.columnSpan!(remoteIndex, cityCol), 2);

        // Collapse Location group: Country hides, so City must have span 1.
        before.header!.onFoldChanged!(
          const MzColumnFoldChange('location', expanded: false),
        );
        await tester.pump();

        final after = tester.widget<MzTable>(find.byType(MzTable));
        expect(after.mergedCells!.columnSpan!(remoteIndex, cityCol), 1);
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );

    test('RowLook.accent uses BorderDirectional for RTL support', () {
      final decoration = RowLook.accent.decoration(MzTableColors.neutral)!;
      expect(decoration.border, isA<BorderDirectional>());
      expect(RowLook.accent.dart, contains('BorderDirectional(start:'));
    });

    testWidgets(
      'DemoSlots.swipeActions resolves destructive color from tokens',
      (tester) async {
        const tokens = MzTableTokens.fallback;
        await tester.pumpWidget(
          MaterialApp(
            home: MzTableTheme(
              data: MzTableThemeData.fromTokens(tokens),
              child: Scaffold(
                body: Builder(
                  builder: (context) => DemoSlots.swipeActions(
                    context,
                    MzSwipeActionsDetails(
                      side: MzSwipeSide.end,
                      actionWidth: 72,
                      perform: (_) {},
                      actions: [
                        MzSwipeAction(
                          label: 'Archive',
                          icon: Icons.archive_outlined,
                          onPressed: (_) {},
                        ),
                        MzSwipeAction(
                          label: 'Delete',
                          icon: Icons.delete_outline,
                          destructive: true,
                          onPressed: (_) {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final buttons = tester
            .widgetList<IconButton>(find.byType(IconButton))
            .toList();
        expect(buttons, hasLength(2));
        final archiveBg = buttons[0].style!.backgroundColor!.resolve({});
        final deleteBg = buttons[1].style!.backgroundColor!.resolve({});
        expect(archiveBg, tokens.colors.primary);
        expect(deleteBg, tokens.colors.error);
      },
    );

    testWidgets(
      'PinnedRowsPage right-click on Total summary row opens no menu',
      (tester) async {
        await pumpPage(tester, 'pinned-rows', rowCount: 10);
        final totalRow = shownItems<Employee>().first;
        expect(totalRow.id, lessThan(0));
        await tester.tapAt(
          cellAt(tester, totalRow, 'Name'),
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(find.text('Pin to top'), findsNothing);
        expect(find.byType(MzTableMaterialContextMenu), findsNothing);
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );

    testWidgets(
      'context-menu, row-selection and cell-column-selection inherit global '
      'MzTableTheme tokens, icons and borders via MzTableTheme.merge',
      (tester) async {
        const customIcons = MzTableIcons(
          sortAscending: Icons.north,
          sortDescending: Icons.south,
        );
        for (final id in [
          'context-menu',
          'row-selection',
          'cell-column-selection',
        ]) {
          final settings = await pumpPage(tester, id, rowCount: 10);
          settings
            ..look = GalleryLook.cupertino
            ..icons = customIcons
            ..tableTheme = const MzTableThemeData(dataRowHeight: 54);
          await tester.pumpAndSettle();

          final tableElement = tester.element(find.byType(MzTable));
          final theme = MzTableTheme.of(tableElement);
          final tokens = MzTableTokens.of(tableElement);
          expect(theme.dataRowHeight, 54, reason: '$id inherits dataRowHeight');
          expect(theme.border, isNotNull, reason: '$id inherits grid borders');
          expect(
            tokens.icons.sortAscending,
            Icons.north,
            reason: '$id inherits icon set',
          );
          expect(tester.takeException(), isNull, reason: id);
          await unmountPage(tester);
        }
      },
    );
  });
}
