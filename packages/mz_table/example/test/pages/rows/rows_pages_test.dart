import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';

import '../page_test_utils.dart';

/// Drags (mouse) from [from] by [dy] in small steps and drops; with [hold]
/// it first holds for a long press.
Future<void> _dragRow(
  WidgetTester tester,
  Offset from,
  double dy, {
  bool hold = false,
}) async {
  final gesture = await tester.startGesture(
    from,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump(hold ? kLongPressTimeout : Duration.zero);
  const steps = 20;
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(Offset(0, dy / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the group rows page adds rows inside groups', (tester) async {
    await pumpPage(tester, 'group-rows', rowCount: 10);
    int customRows() {
      final rows = tester.widget<MzTable>(find.byType(MzTable)).delegate;
      var n = 0;
      for (var i = 0; i < rows.rowCount; i++) {
        if (rows.rowKindAt(i) == MzTableRowKind.custom) n++;
      }
      return n;
    }

    expect(find.textContaining('Add employee to'), findsWidgets);
    final both = customRows();
    expect(both, greaterThan(0));
    final add = find.byKey(const ValueKey('switch-Add row after each group'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pump();
    expect(find.textContaining('Add employee to'), findsNothing);
    expect(customRows(), both ~/ 2);
    final gutter = find.byKey(const ValueKey('switch-Gutter with the marker'));
    await tester.ensureVisible(gutter);
    await tester.tap(gutter);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  for (final id in ['row-reorder', 'group-drag', 'row-height', 'custom-rows']) {
    testWidgets(
      '$id takes a click and the arrow keys',
      (tester) => exercisePage(tester, id),
    );
  }

  testWidgets('the row reorder page moves a row by its grip, and stops '
      'once sorted', (tester) async {
    await pumpPage(tester, 'row-reorder');
    expect(readout('order:'), contains('order: 1 2 3 4 5'));
    // Inactive employees are locked: drag the first active one.
    final row = tester.getRect(
      rowOf(shownItems<Employee>().firstWhere((e) => e.active)).first,
    );
    // The grip column is the first, 44 wide.
    await _dragRow(
      tester,
      Offset(row.left + 22, row.center.dy),
      row.height * 2.6,
    );
    expect(readout('order:'), contains('order: 2 3 4 1 5'));
    await tapButton(tester, 'Sort by name');
    expect(readout('order:'), startsWith('rows in list order: false'));
    await unmountPage(tester);
  });

  testWidgets('the group drag page moves a line into another phase', (
    tester,
  ) async {
    await pumpPage(tester, 'group-drag');
    final rows = bodyRows();
    // The Design group row, its first line.
    expect(nextDelegate().groupAt(rows[0].$1)!.key, 'phase:Design');
    final line = rows[1].$2;
    // Rows pick up by a long press here: flutter_test runs as Android.
    await _dragRow(tester, line.center, line.height * 4, hold: true);
    expect(
      find.textContaining(
        'MzRowMove(indexes: [1], insert: 6, to: 5, '
        'toGroup: phase:Build)',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    // The data applied it: L1 is in Build now, after the line it was
    // dropped behind, and Design keeps its other two lines.
    final rowsNow = nextDelegate();
    final at = rowsNow.indexOfRowKey('L1')!;
    final groupRow = rowsNow.groupRowOf(at)!;
    expect(rowsNow.groupAt(groupRow)!.value, 'Build');
    expect(rowsNow.rowKey(at - 1), 'L4');
    expect(rowsNow.rowKey(at + 1), 'L5');
    expect(rowsNow.groupAt(0)!.count, 2);
    await unmountPage(tester);
  });

  testWidgets('the row height page sizes rows by content, one height or '
      'per row', (tester) async {
    await pumpPage(tester, 'row-height');
    Set<double> heights() => dataRowHeights<Employee>();
    expect(heights().length, greaterThan(1), reason: 'rows fit their bio');
    await choose(
      tester,
      'Fit content (no itemExtent)',
      'One height (MzTable.itemExtent)',
    );
    expect(heights(), {40});
    await choose(
      tester,
      'One height (MzTable.itemExtent)',
      'Per row (MzTable.itemExtentBuilder)',
    );
    expect(heights(), {40, 80}, reason: 'lead rows are twice as high');
    await unmountPage(tester);
  });

  testWidgets('the custom rows page drops its summary banner', (tester) async {
    await pumpPage(tester, 'custom-rows');
    expect(readout('rowCount'), startsWith('rowCount: 33'));
    expect(readout('rowCount'), contains('custom rows: 8'));
    await tester.tap(find.byKey(const ValueKey('switch-Summary banner')));
    await tester.pump();
    expect(readout('rowCount'), startsWith('rowCount: 32'));
    expect(readout('rowCount'), contains('custom rows: 7'));
    await unmountPage(tester);
  });
}
