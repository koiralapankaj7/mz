// Each basics page under the pointer and the keys (exercisePage), the
// first test of the folder; gallery_test opens every page too.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/pages/tree/employee_detail_panel.dart';

import '../page_test_utils.dart';

void main() {
  for (final id in [
    'quick-start',
    'gestures',
    'row-states',
    'painted-cells',
    'tooltips',
  ]) {
    testWidgets(
      '$id takes a click and the arrow keys',
      (tester) => exercisePage(tester, id),
    );
  }

  testWidgets('the gestures page logs a cell tap by its MzTableVicinity', (
    tester,
  ) async {
    await pumpPage(tester, 'gestures');
    final first = shownItems<Employee>().first;
    await tester.tapAt(
      cellAt(tester, first, 'Name'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(kDoubleTapTimeout);
    expect(find.textContaining('onCellTap row 0, column name'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('playground keeps usable table height at 1440x360', (
    tester,
  ) async {
    await pumpPage(tester, 'playground', size: const Size(1440, 360));
    expect(
      tester.getSize(find.byType(MzTable)).height,
      greaterThanOrEqualTo(280),
    );
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('playground status bar reflects active cell-range selection', (
    tester,
  ) async {
    await pumpPage(tester, 'playground');
    final table = tester.widget<MzTable>(find.byType(MzTable));
    expect(find.textContaining('cells selected'), findsNothing);
    table.controller!.range.setRange(const MzCellRange(0, 'id', 3, 'city'));
    await tester.pump();
    // The last row shows City over Country, so the range reaches Country; three
    // more cells are covered (Level in row 1, Country in rows 1 and 3).
    expect(find.text('25 cells selected (4 × 7)'), findsOneWidget);
    table.controller!.range.clear();
    await tester.pump();
    expect(find.textContaining('cells selected'), findsNothing);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('playground detail panel accommodates 2.0x text scale cleanly', (
    tester,
  ) async {
    final settings = await pumpPage(tester, 'playground');
    final height1x = tester.getSize(find.byType(EmployeeDetailPanel)).height;
    settings.textScale = 2.0;
    await tester.pumpAndSettle();
    final height2x = tester.getSize(find.byType(EmployeeDetailPanel)).height;
    expect(height2x, greaterThan(height1x));
    expect(height2x, greaterThan(150));
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets(
    'playground Delete/Backspace/Ctrl+X on Start date does not crash',
    (tester) async {
      await pumpPage(tester, 'playground', rowCount: 10);
      final table = tester.widget<MzTable>(find.byType(MzTable));
      final before = shownItems<Employee>().first.startDate;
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
      expect(tester.takeException(), isNull);
      expect(shownItems<Employee>().first.startDate, before);

      table.clipboard!.onCut!(
        const MzCellCut(
          [MzCellRange.cell(0, 'start')],
          [
            [''],
          ],
          cells: [
            (0, ['start']),
          ],
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(shownItems<Employee>().first.startDate, before);
      await unmountPage(tester);
    },
  );

  testWidgets('playground upward fill-handle drag fills target rows', (
    tester,
  ) async {
    await pumpPage(tester, 'playground', rowCount: 10);
    final table = tester.widget<MzTable>(find.byType(MzTable));
    // Turn off merged cells so city text is plain city.
    final mergeSwitch = find.byKey(
      const ValueKey(
        'switch-Merged cells (City+Country, Principal Role+Level)',
      ),
    );
    await tester.ensureVisible(mergeSwitch);
    await tester.tap(mergeSwitch);
    await tester.pump();

    final rows = shownItems<Employee>();
    final sourceCity = rows[3].city;
    // Ensure rows 1 and 2 have a distinct city first so the fill is observable.
    rows[1].city = 'OldCity1';
    rows[2].city = 'OldCity2';

    table.editing!.onFill!(
      const MzCellFill(
        source: MzCellRange(3, 'city', 3, 'city'),
        target: MzCellRange(3, 'city', 1, 'city'),
        sourceRows: [3],
        sourceColumns: ['city'],
        targetRows: [2, 1],
        targetColumns: ['city'],
      ),
    );
    await tester.pump();
    expect(shownItems<Employee>()[1].city, sourceCity);
    expect(shownItems<Employee>()[2].city, sourceCity);
    expect(table.controller!.range.ranges.single.focusRow, 1);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('playground fills and pastes a value, not its rounded text', (
    tester,
  ) async {
    await pumpPage(tester, 'playground', rowCount: 10);
    final table = tester.widget<MzTable>(find.byType(MzTable));
    final rows = shownItems<Employee>();
    rows[0].bonus = 3.456;
    table.editing!.onFill!(
      const MzCellFill(
        source: MzCellRange(0, 'bonus', 0, 'bonus'),
        target: MzCellRange(0, 'bonus', 1, 'bonus'),
        sourceRows: [0],
        sourceColumns: ['bonus'],
        targetRows: [1],
        targetColumns: ['bonus'],
      ),
    );
    table.clipboard!.onPaste!(
      MzCellPaste(
        targetRows: const [2],
        targetColumns: const ['bonus'],
        rowKey: '${rows[2].id}',
        values: const [
          ['3.5'],
        ],
        sourceAt: (_, _) => const MzCopiedCell(3.456, columnId: 'bonus'),
      ),
    );
    await tester.pump();
    expect(
      [for (final e in shownItems<Employee>().take(3)) e.bonus],
      [3.456, 3.456, 3.456],
    );
    await unmountPage(tester);
  });

  testWidgets('playground Commit all enforces Principal >= 120k validation', (
    tester,
  ) async {
    await pumpPage(tester, 'playground', rowCount: 25);
    await choose(tester, 'Cell', 'Batch');

    final rows = shownItems<Employee>();
    final principalIdx = rows.indexWhere((e) => e.level == Level.principal);
    expect(principalIdx, greaterThanOrEqualTo(0));
    final principal = rows[principalIdx];
    final originalSalary = principal.salary;

    final table = tester.widget<MzTable>(find.byType(MzTable));
    table.editing!.onEdit!(
      MzCellEditEnd(
        row: principalIdx,
        rowKey: '${principal.id}',
        columnId: 'salary',
        value: 50000.0,
        oldValue: originalSalary,
        reason: MzCellEditEndReason.enter,
      ),
    );
    await tester.pump();

    // Commit all with Row validation ON: must refuse salary < 120,000.
    await tapButton(tester, 'Commit all');
    expect(shownEmployee(principal.id).salary, originalSalary);

    // Turning Row validation OFF allows Commit all to write the staged edit.
    final validateSwitch = find.byKey(
      const ValueKey('switch-Row validation (Principal >= 120k)'),
    );
    await tester.ensureVisible(validateSwitch);
    await tester.tap(validateSwitch);
    await tester.pump();
    await tapButton(tester, 'Commit all');
    expect(shownEmployee(principal.id).salary, 50000.0);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets(
    'playground editing merged Remote City does not duplicate country',
    (tester) async {
      await pumpPage(tester, 'playground');
      final rows = shownItems<Employee>();
      final remoteIdx = rows.indexWhere((e) => e.remote);
      expect(remoteIdx, greaterThanOrEqualTo(0));
      final remote = rows[remoteIdx];
      final country = remote.country;

      final table = tester.widget<MzTable>(find.byType(MzTable));
      // Simulate editing merged display text "Austin, USA" -> "Dallas, USA".
      table.editing!.onEdit!(
        MzCellEditEnd(
          row: remoteIdx,
          rowKey: '${remote.id}',
          columnId: 'city',
          value: 'Dallas, $country',
          oldValue: remote.city,
          reason: MzCellEditEndReason.enter,
        ),
      );
      await tester.pump();
      expect(shownEmployee(remote.id).city, 'Dallas');

      // Fill-dragging a merged remote city onto another same-country row also
      // strips the country suffix cleanly.
      final otherIdx = remoteIdx == 0 ? 1 : 0;
      rows[otherIdx].country = country;
      table.editing!.onFill!(
        MzCellFill(
          source: MzCellRange(remoteIdx, 'city', remoteIdx, 'city'),
          target: MzCellRange(remoteIdx, 'city', otherIdx, 'city'),
          sourceRows: [remoteIdx],
          sourceColumns: const ['city'],
          targetRows: [otherIdx],
          targetColumns: const ['city'],
        ),
      );
      await tester.pump();
      expect(shownItems<Employee>()[otherIdx].city, 'Dallas');
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    },
  );

  testWidgets(
    'playground column toggles preserve user column state and City pin updates',
    (tester) async {
      await pumpPage(tester, 'playground', rowCount: 10);
      MzTable currentTable() => tester.widget<MzTable>(find.byType(MzTable));
      MzColumn col(Object id) =>
          MzColumnPlan(currentTable().columns).allLeaves
              .firstWhere((c) => c.id == id);

      // Apply custom user column state: resize salary, hide bonus, pin rating.
      currentTable().columnResizing!.onResize(
        const MzColumnResizeEnd(
          columnId: 'salary',
          widths: {'salary': 245},
          reason: MzColumnResizeReason.drag,
        ),
      );
      currentTable().columnHiding!.onChanged!(
        const MzColumnVisibilityChange(['bonus'], visible: false),
      );
      currentTable().pinning!.onPinChanged!(
        const MzColumnPinChange({'rating': MzColumnPin.leading}),
      );
      await tester.pump();

      for (final label in [
        'Merged cells (City+Country, Principal Role+Level)',
        'Row spans (Department)',
        'Cell notes',
        'Scrolled-past City pin',
      ]) {
        final sw = find.byKey(ValueKey('switch-$label'));
        await tester.ensureVisible(sw);
        await tester.tap(sw);
        await tester.pump();
        expect(
          (col('salary').width as MzResizableColumnWidth).initial,
          245,
          reason: 'salary width preserved after $label',
        );
        expect(
          col('bonus').hidden,
          isTrue,
          reason: 'bonus hidden preserved after $label',
        );
        expect(
          col('rating').pin,
          MzColumnPin.leading,
          reason: 'rating pin preserved after $label',
        );
      }

      // Scrolled-past City pin took effect and toggles cleanly back to none.
      expect(col('city').pin, MzColumnPin.leadingWhenScrolledPast);
      final cityPinSwitch = find.byKey(
        const ValueKey('switch-Scrolled-past City pin'),
      );
      await tester.ensureVisible(cityPinSwitch);
      await tester.tap(cityPinSwitch);
      await tester.pump();
      expect(col('city').pin, MzColumnPin.none);
      expect((col('salary').width as MzResizableColumnWidth).initial, 245);
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    },
  );

  testWidgets(
    'playground Cell notes OFF clears noteOf on Name and Department',
    (tester) async {
      await pumpPage(tester, 'playground', rowCount: 10);
      MzColumn col(Object id) =>
          MzColumnPlan(tester.widget<MzTable>(find.byType(MzTable)).columns)
              .allLeaves
              .firstWhere((c) => c.id == id);

      expect(col('name').noteOf, isNotNull);
      expect(col('department').noteOf, isNotNull);

      final notesSwitch = find.byKey(const ValueKey('switch-Cell notes'));
      await tester.ensureVisible(notesSwitch);
      await tester.tap(notesSwitch);
      await tester.pump();

      expect(col('name').noteOf, isNull);
      expect(col('department').noteOf, isNull);

      await tester.tap(notesSwitch);
      await tester.pump();
      expect(col('name').noteOf, isNotNull);
      expect(col('department').noteOf, isNotNull);
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    },
  );

  testWidgets(
    'playground Row swiping (touch) compacts columns so touch swipe works and '
    'restores columns on OFF',
    (tester) async {
      await pumpPage(tester, 'playground', rowCount: 10);
      MzTable currentTable() => tester.widget<MzTable>(find.byType(MzTable));
      int visibleLeafCount() =>
          MzColumnPlan(currentTable().columns).allLeaves
              .where((c) => !c.hidden)
              .length;

      final beforeCount = visibleLeafCount();
      expect(beforeCount, greaterThan(6));

      final swipeSwitch = find.byKey(
        const ValueKey('switch-Row swiping (touch)'),
      );
      await tester.ensureVisible(swipeSwitch);
      await tester.tap(swipeSwitch);
      await tester.pumpAndSettle();

      // Columns compacted so the table fits horizontally and touch swipe works.
      expect(visibleLeafCount(), lessThanOrEqualTo(4));
      final first = shownItems<Employee>().first;
      final wasActive = first.active;

      // Touch drag to the right reveals the start action ("Toggle active").
      await tester.drag(rowOf<Employee>(first).first, const Offset(300, 0));
      await tester.pumpAndSettle();

      expect(find.text('Toggle active'), findsOneWidget);
      await tester.tap(find.text('Toggle active'));
      await tester.pumpAndSettle();
      expect(shownEmployee(first.id).active, !wasActive);

      // Toggling Row swiping OFF restores the normal columns.
      await tester.ensureVisible(swipeSwitch);
      await tester.tap(swipeSwitch);
      await tester.pumpAndSettle();
      expect(visibleLeafCount(), beforeCount);
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    },
  );

  testWidgets(
    'playground Group by Department switch stays synced with table grouping',
    (tester) async {
      await pumpPage(tester, 'playground', rowCount: 10);
      final groupSwitch = find.byKey(
        const ValueKey('switch-Group by Department'),
      );
      SwitchListTile tile() => tester.widget<SwitchListTile>(groupSwitch);
      expect(tile().value, isFalse);

      // Open group panel so grouping callback is active, then group via panel.
      final panelSwitch = find.byKey(
        const ValueKey('switch-Group panel (drag header)'),
      );
      await tester.ensureVisible(panelSwitch);
      await tester.tap(panelSwitch);
      await tester.pump();

      final table = tester.widget<MzTable>(find.byType(MzTable));
      table.grouping!.onGroupingChanged!(
        const MzGroupingChange(['department']),
      );
      await tester.pump();
      expect(tile().value, isTrue);

      table.grouping!.onGroupingChanged!(const MzGroupingChange([]));
      await tester.pump();
      expect(tile().value, isFalse);
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    },
  );

  testWidgets('playground context menu shows only one Copy entry', (
    tester,
  ) async {
    await pumpPage(tester, 'playground', rowCount: 10);
    final first = shownItems<Employee>().first;
    await clickCell(tester, first, 'Name', buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Toggle detail'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });
}
