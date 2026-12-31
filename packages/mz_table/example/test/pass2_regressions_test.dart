import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/workflow_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';

import 'pages/page_test_utils.dart';

void main() {
  group('Pass-2 #1: pin-budget mobile 2.0x text scale overflow', () {
    testWidgets(
      'pin-budget renders at 390x844 @ 2.0x text scale without overflow',
      (tester) async {
        final settings = await pumpPage(
          tester,
          'pin-budget',
          size: const Size(390, 844),
        );
        settings.textScale = 2.0;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(MzTable), findsOneWidget);
        expect(tester.getSize(find.byType(MzTable)).height, greaterThan(100));
        expect(readout('plan.solve('), contains('leading:'));
        await unmountPage(tester);
      },
    );
  });

  group('Pass-2 #2: group-drag multi-row drag on Select-All & allExcept', () {
    testWidgets(
      'dragItems collects all visible data rows on Select-All and excludes '
      'deselected rows on allExcept',
      (tester) async {
        await pumpPage(tester, 'group-drag');
        var table = tester.widget<MzTable>(find.byType(MzTable));
        final dataIndices = <int>[
          for (var i = 0; i < table.delegate.rowCount; i++)
            if (table.delegate.rowKindAt(i).isRow) i,
        ];
        expect(dataIndices, hasLength(14));

        // Select-All (all == true, keys == {}).
        table.selection!.onChanged!(
          const MzRowSelectionChange(
            allExcept: {},
            scope: MzSelectAllScope.loaded,
          ),
        );
        await tester.pump();

        table = tester.widget<MzTable>(find.byType(MzTable));
        expect(table.selection!.selected!.all, isTrue);
        final draggedAll = table.rowReordering!.dragItems!(dataIndices.first);
        expect(draggedAll, equals(dataIndices));

        // allExcept: deselect first data row, drag second data row.
        final excludedKey = table.delegate.rowKey(dataIndices.first)!;
        table.selection!.onChanged!(
          MzRowSelectionChange(deselected: {excludedKey}),
        );
        await tester.pump();

        table = tester.widget<MzTable>(find.byType(MzTable));
        expect(table.selection!.selected!.all, isTrue);
        expect(table.selection!.selected!.keys, contains(excludedKey));

        final draggedExcept = table.rowReordering!.dragItems!(dataIndices[1]);
        expect(draggedExcept, hasLength(13));
        expect(draggedExcept, isNot(contains(dataIndices.first)));
        expect(draggedExcept, contains(dataIndices[1]));
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );
  });

  group('Pass-2 #3: documents filtered Select-All scopes to visible rows', () {
    testWidgets(
      'searching Safety and selecting all selects only the 1 visible row',
      (tester) async {
        await pumpPage(tester, 'documents');
        final searchField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == 'Search Documents',
        );
        await tester.enterText(searchField, 'Safety');
        await tester.pump();

        final visibleDocs = shownItems<DocNode>();
        expect(visibleDocs, hasLength(1));
        expect(visibleDocs.single.name, contains('Safety'));

        final table = tester.widget<MzTable>(find.byType(MzTable));
        expect(table.selection!.selectAll, MzSelectAllScope.loaded);
        await tester.tapAt(headerCheckbox(tester, visibleDocs.single, 'Name'));
        await tester.pump();

        expect(find.text('1 Selected'), findsOneWidget);
        expect(readout('selected:'), contains('selected: 1'));

        // Clearing search must keep only that 1 row selected, never hidden
        // ones.
        await tester.enterText(searchField, '');
        await tester.pump();
        expect(shownItems<DocNode>().length, greaterThan(1));
        expect(find.text('1 Selected'), findsOneWidget);
        expect(readout('selected:'), contains('selected: 1'));
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );
  });

  group('Pass-2 #4: ShowcasePageBar responsive layout on mobile', () {
    for (final id in const [
      'forecasting',
      'documents',
      'meeting-agenda',
      'timesheet-approval',
    ]) {
      for (final scale in const [1.0, 1.5, 2.0]) {
        testWidgets('$id ShowcasePageBar actions are unclipped and tappable at '
            '390x844 @ ${scale}x', (tester) async {
          final settings = await pumpPage(
            tester,
            id,
            size: const Size(390, 844),
          );
          settings.textScale = scale;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final bar = find.byType(ShowcasePageBar);
          expect(bar, findsOneWidget);
          final buttons = find.descendant(
            of: bar,
            matching: find.byType(ShowcaseButton),
          );
          expect(buttons, findsWidgets);
          for (final element in buttons.evaluate()) {
            final rect = tester.getRect(find.byWidget(element.widget));
            expect(
              rect.left,
              greaterThanOrEqualTo(0),
              reason: '$id @ ${scale}x button left clipped: $rect',
            );
            expect(
              rect.right,
              lessThanOrEqualTo(390.5),
              reason: '$id @ ${scale}x button right clipped: $rect',
            );
            expect(rect.width, greaterThan(0));
            expect(rect.height, greaterThan(0));
          }

          await tester.ensureVisible(buttons.first);
          await tester.tap(buttons.first);
          await tester.pump();
          expect(tester.takeException(), isNull);
          await unmountPage(tester);
        });
      }
    }
  });

  group('Pass-2 #5, #7, #8, #9: PlaygroundPage fixes', () {
    testWidgets(
      'Fill Handle and Paste on merged City and Role do not corrupt target '
      'rows across countries or levels',
      (tester) async {
        await pumpPage(tester, 'playground', rowCount: 30);
        final table = tester.widget<MzTable>(find.byType(MzTable));
        final items = shownItems<Employee>();

        // Merged City (remote) -> different country target.
        final srcCityIdx = items.indexWhere((e) => e.remote);
        final srcCity = items[srcCityIdx];
        final dstCityIdx = items.indexWhere(
          (e) => e.id != srcCity.id && e.country != srcCity.country,
        );
        final dstCity = items[dstCityIdx];
        expect(srcCityIdx, greaterThanOrEqualTo(0));
        expect(dstCityIdx, greaterThanOrEqualTo(0));

        // Fill Handle from merged City cell.
        table.editing!.onFill!(
          MzCellFill(
            source: MzCellRange.cell(srcCityIdx, 'city'),
            target: MzCellRange.cell(dstCityIdx, 'city'),
            sourceRows: [srcCityIdx],
            sourceColumns: const ['city'],
            targetRows: [dstCityIdx],
            targetColumns: const ['city'],
          ),
        );
        await tester.pump();
        expect(shownEmployee(dstCity.id).city, srcCity.city);

        // Paste merged display text "City, Country" into different country row.
        table.clipboard!.onPaste!(
          MzCellPaste(
            targetRows: [dstCityIdx],
            targetColumns: const ['city'],
            rowKey: '${dstCity.id}',
            values: [
              ['${srcCity.city}, ${srcCity.country}'],
            ],
          ),
        );
        await tester.pump();
        expect(shownEmployee(dstCity.id).city, srcCity.city);

        // Merged Role (Principal) -> non-Principal target.
        final srcRoleIdx = items.indexWhere((e) => e.level == Level.principal);
        final srcRole = items[srcRoleIdx];
        final dstRoleIdx = items.indexWhere(
          (e) => e.id != srcRole.id && e.level != Level.principal,
        );
        final dstRole = items[dstRoleIdx];
        expect(srcRoleIdx, greaterThanOrEqualTo(0));
        expect(dstRoleIdx, greaterThanOrEqualTo(0));

        // Fill Handle from merged Role cell.
        table.editing!.onFill!(
          MzCellFill(
            source: MzCellRange.cell(srcRoleIdx, 'role'),
            target: MzCellRange.cell(dstRoleIdx, 'role'),
            sourceRows: [srcRoleIdx],
            sourceColumns: const ['role'],
            targetRows: [dstRoleIdx],
            targetColumns: const ['role'],
          ),
        );
        await tester.pump();
        expect(shownEmployee(dstRole.id).role, srcRole.role);

        // Paste merged display text "Role (Principal)" into non-Principal row.
        table.clipboard!.onPaste!(
          MzCellPaste(
            targetRows: [dstRoleIdx],
            targetColumns: const ['role'],
            rowKey: '${dstRole.id}',
            values: [
              ['${srcRole.role} (${srcRole.level.label})'],
            ],
          ),
        );
        await tester.pump();
        expect(shownEmployee(dstRole.id).role, srcRole.role);

        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );

    testWidgets(
      'inverted selection (allExcept) count stays accurate when filtered',
      (tester) async {
        await pumpPage(tester, 'playground');
        final rowSelectSwitch = find.byKey(
          const ValueKey('switch-Row selection (vs cell/range)'),
        );
        await tester.ensureVisible(rowSelectSwitch);
        await tester.tap(rowSelectSwitch);
        await tester.pump();

        var table = tester.widget<MzTable>(find.byType(MzTable));
        final allItems = shownItems<Employee>();
        final target = allItems.last;
        final excluded = {for (final e in allItems.take(5)) '${e.id}'};
        expect(excluded, isNot(contains('${target.id}')));

        // Select all except the first 5 rows.
        table.selection!.onChanged!(
          MzRowSelectionChange(
            allExcept: excluded,
            scope: MzSelectAllScope.all,
          ),
        );
        await tester.pump();

        // Filter down to a single row that is NOT in the excluded set.
        table = tester.widget<MzTable>(find.byType(MzTable));
        table.filtering!.onChanged!(
          MzFilterChange(
            MzColumnFilterInput(columnId: 'name', text: target.name),
          ),
        );
        await tester.pump();

        final visibleCount = shownItems<Employee>().length;
        expect(visibleCount, greaterThan(0));
        expect(visibleCount, lessThan(excluded.length));

        final statusBar = tester.widget<MzTableStatusBar>(
          find.byType(MzTableStatusBar),
        );
        expect(statusBar.selectedRowCount, visibleCount);
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );

    testWidgets(
      'merged City+Country and Role+Level do not span across pin boundaries',
      (tester) async {
        await pumpPage(tester, 'playground', rowCount: 30);
        var table = tester.widget<MzTable>(find.byType(MzTable));
        final items = shownItems<Employee>();
        final remoteIdx = items.indexWhere((e) => e.remote);
        final principalIdx = items.indexWhere(
          (e) => e.level == Level.principal,
        );
        var cityCol = mzLeaves(table.columns).firstWhere((c) => c.id == 'city');
        var roleCol = mzLeaves(table.columns).firstWhere((c) => c.id == 'role');

        expect(table.mergedCells!.columnSpan!(remoteIdx, cityCol), 2);
        expect(table.mergedCells!.columnSpan!(principalIdx, roleCol), 2);

        // Pin city leading (while country stays unpinned in body).
        table.pinning!.onPinChanged!(
          const MzColumnPinChange({'city': MzColumnPin.leading}),
        );
        await tester.pump();
        table = tester.widget<MzTable>(find.byType(MzTable));
        cityCol = mzLeaves(table.columns).firstWhere((c) => c.id == 'city');
        expect(table.mergedCells!.columnSpan!(remoteIdx, cityCol), 1);

        // Pin role leading (while level stays unpinned in body).
        table.pinning!.onPinChanged!(
          const MzColumnPinChange({'role': MzColumnPin.leading}),
        );
        await tester.pump();
        table = tester.widget<MzTable>(find.byType(MzTable));
        roleCol = mzLeaves(table.columns).firstWhere((c) => c.id == 'role');
        expect(table.mergedCells!.columnSpan!(principalIdx, roleCol), 1);

        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );

    testWidgets(
      'clearing Start date does not create phantom dirty mark or undo step',
      (tester) async {
        await pumpPage(tester, 'playground', rowCount: 10);
        final table = tester.widget<MzTable>(find.byType(MzTable));
        final first = shownItems<Employee>().first;
        final originalDate = first.startDate;

        table.clipboard!.onClear!(
          const MzCellClear(
            [
              MzCellRange.cell(0, 'start'),
            ],
            cells: [
              (0, ['start']),
            ],
          ),
        );
        await tester.pump();

        expect(shownEmployee(first.id).startDate, originalDate);
        expect(table.cellMarks!.isDirtyAt('${first.id}', 'start'), isFalse);

        final undoButton = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Undo'),
        );
        expect(undoButton.onPressed, isNull);

        table.clipboard!.onCut!(
          const MzCellCut(
            [MzCellRange.cell(0, 'start')],
            [
              ['2020-01-01'],
            ],
            cells: [
              (0, ['start']),
            ],
          ),
        );
        await tester.pump();
        expect(table.cellMarks!.isDirtyAt('${first.id}', 'start'), isFalse);
        final undoAfterCut = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Undo'),
        );
        expect(undoAfterCut.onPressed, isNull);
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );
  });

  group('Pass-2 #6: IndexTableData prunes pending & errors on row delete', () {
    test('removing a pending/invalid row via edits.remove or remove prunes '
        'pending, errors, and rowErrors and notifies listeners', () {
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
        columns: [factory.id(), factory.name(), factory.salary()],
      );
      addTearDown(data.dispose);

      var notifications = 0;
      data.addListener(() => notifications++);

      final e0 = data.itemAt(0)!;
      final k0 = data.keyOf(e0);
      data
        ..stage(e0, 'salary', 50000.0)
        ..setValidation(k0, 'name', const MzValidation.error('bad name'));
      expect(
        data.commitRow(
          k0,
          validateRow: (_, _) => const MzValidation.error('row refused'),
        ),
        isFalse,
      );
      expect(data.pending.containsKey(k0), isTrue);
      expect(data.errors.containsKey(k0), isTrue);
      expect(data.rowErrorOf(k0), isNotNull);

      notifications = 0;
      data.edits.remove(k0);
      expect(data.pending, isEmpty);
      expect(data.errors, isEmpty);
      expect(data.rowErrorOf(k0), isNull);
      expect(notifications, greaterThan(0));

      // Also verify direct data.remove(key).
      final e1 = data.itemAt(0)!;
      final k1 = data.keyOf(e1);
      data
        ..stage(e1, 'salary', 60000.0)
        ..setValidation(k1, 'salary', const MzValidation.error('bad salary'));
      expect(data.pending.containsKey(k1), isTrue);

      notifications = 0;
      data.remove(k1);
      expect(data.pending, isEmpty);
      expect(data.errors, isEmpty);
      expect(notifications, greaterThan(0));
    });
  });

  group('Pass-2 #10: RequisitionsPage Select first PO under all/allExcept', () {
    testWidgets(
      'Select first PO preserves all/allExcept selection and removes PO keys '
      'from exclusions',
      (tester) async {
        await pumpPage(tester, 'requisitions');
        var table = tester.widget<MzTable>(find.byType(MzTable));
        final lines = shownItems<ReqLine>();
        final firstPoId = lines.first.order;
        final po1Line = lines.firstWhere((l) => l.order == firstPoId);
        final otherPoLine = lines.firstWhere((l) => l.order != firstPoId);

        // Select-All, then tap "Select first PO": must stay all selected.
        table.selection!.onChanged!(
          const MzRowSelectionChange(
            allExcept: {},
            scope: MzSelectAllScope.all,
          ),
        );
        await tester.pump();
        await tapButton(tester, 'Select first PO');

        table = tester.widget<MzTable>(find.byType(MzTable));
        expect(table.selection!.selected!.all, isTrue);
        expect(table.selection!.selected!.keys, isEmpty);

        // allExcept with one key from PO 1 and one key from another PO.
        table.selection!.onChanged!(
          MzRowSelectionChange(
            allExcept: {'${po1Line.id}', '${otherPoLine.id}'},
            scope: MzSelectAllScope.all,
          ),
        );
        await tester.pump();
        await tapButton(tester, 'Select first PO');

        table = tester.widget<MzTable>(find.byType(MzTable));
        final sel = table.selection!.selected!;
        expect(sel.all, isTrue);
        expect(sel.contains('${po1Line.id}'), isTrue);
        expect(sel.contains('${otherPoLine.id}'), isFalse);
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );
  });

  group('Pass-2 #11: FramePage Select 5-star rows & readout under all', () {
    testWidgets(
      'Select 5-star rows and readout handle Ctrl+A / allExcept cleanly',
      (tester) async {
        await pumpPage(tester, 'frame');
        var table = tester.widget<MzSliverTable>(find.byType(MzSliverTable));

        // Select-All.
        table.selection!.onChanged!(
          const MzRowSelectionChange(
            allExcept: {},
            scope: MzSelectAllScope.all,
          ),
        );
        await tester.pump();
        expect(readout('selected rows:'), contains('selected rows: 20'));

        // Toggle "Select 5-star rows": all 20 rows must stay selected.
        final fiveStarSwitch = find.byKey(
          const ValueKey('switch-Select 5-star rows'),
        );
        await tester.ensureVisible(fiveStarSwitch);
        await tester.tap(fiveStarSwitch);
        await tester.pump();

        table = tester.widget<MzSliverTable>(find.byType(MzSliverTable));
        expect(table.selection!.selected!.all, isTrue);
        expect(readout('selected rows:'), contains('selected rows: 20'));

        // allExcept excluding one 5-star and one non-5-star employee:
        // with "Select 5-star rows" ON, the 5-star one is included, the
        // non-5-star one stays excluded -> 19 selected.
        final items = shownItems<Employee>();
        final fiveStar = items.firstWhere((e) => e.rating == 5);
        final other = items.firstWhere((e) => e.rating != 5);
        table.selection!.onChanged!(
          MzRowSelectionChange(
            allExcept: {'${fiveStar.id}', '${other.id}'},
            scope: MzSelectAllScope.all,
          ),
        );
        await tester.pump();

        table = tester.widget<MzSliverTable>(find.byType(MzSliverTable));
        expect(table.selection!.selected!.all, isTrue);
        expect(table.selection!.selected!.contains('${fiveStar.id}'), isTrue);
        expect(table.selection!.selected!.contains('${other.id}'), isFalse);
        expect(readout('selected rows:'), contains('selected rows: 19'));
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );
  });

  group('Pass-2 #12: Selection readouts under Select-All on 4 pages', () {
    testWidgets(
      'edit-modes readout shows selected keys & count on Select-All',
      (tester) async {
        await pumpPage(tester, 'edit-modes');
        final table = tester.widget<MzTable>(find.byType(MzTable));
        table.selection!.onChanged!(
          const MzRowSelectionChange(
            allExcept: {},
            scope: MzSelectAllScope.all,
          ),
        );
        await tester.pump();
        expect(readout('selected:'), contains('(20)'));

        table.selection!.onChanged!(
          const MzRowSelectionChange(
            allExcept: {'1'},
            scope: MzSelectAllScope.all,
          ),
        );
        await tester.pump();
        final text = readout('selected:');
        expect(text, contains('(19)'));
        expect(text, isNot(contains('selected: 1,')));
        expect(tester.takeException(), isNull);
        await unmountPage(tester);
      },
    );

    testWidgets('gestures readout shows selected count & keys on Select-All', (
      tester,
    ) async {
      await pumpPage(tester, 'gestures');
      final table = tester.widget<MzTable>(find.byType(MzTable));
      table.selection!.onChanged!(
        const MzRowSelectionChange(allExcept: {}, scope: MzSelectAllScope.all),
      );
      await tester.pump();
      expect(readout('selected rows ('), contains('selected rows (20): 1,'));
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    });

    testWidgets('custom-rows readout counts data rows on Select-All', (
      tester,
    ) async {
      await pumpPage(tester, 'custom-rows');
      final table = tester.widget<MzTable>(find.byType(MzTable));
      var dataRowCount = 0;
      for (var i = 0; i < table.delegate.rowCount; i++) {
        if (table.delegate.rowKindAt(i).isRow) dataRowCount++;
      }
      expect(dataRowCount, greaterThan(0));

      table.selection!.onChanged!(
        const MzRowSelectionChange(allExcept: {}, scope: MzSelectAllScope.all),
      );
      await tester.pump();
      expect(
        readout('selected rows:'),
        contains('selected rows: $dataRowCount'),
      );
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    });

    testWidgets('row-spans readout shows selected keys & count on Select-All', (
      tester,
    ) async {
      await pumpPage(tester, 'row-spans');
      final table = tester.widget<MzTable>(find.byType(MzTable));
      table.selection!.onChanged!(
        const MzRowSelectionChange(allExcept: {}, scope: MzSelectAllScope.all),
      );
      await tester.pump();
      expect(find.textContaining('(20)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    });
  });
}
