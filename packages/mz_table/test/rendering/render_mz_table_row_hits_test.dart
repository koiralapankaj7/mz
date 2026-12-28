// Hit testing follows the paint order: whatever shows at a point, a
// widget cell or a painted one, takes the pointer, never a cell hidden
// under it. Ported from legacy/cell_row/mz_cell_row_render_hits_test:
// the assertions kept, the setup the index API (a one-row table with no
// header; a painted cell's tap is MzTableGestures.onCellTap, a widget
// cell's its own GestureDetector; the cursor cases read the cursor's
// column).

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/table_harness.dart';

Future<(ScrollController, MzTableController, List<Object>, List<Object>)> _pump(
  WidgetTester tester, {
  required Set<Object> mounted,
}) async {
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  final controller = MzTableController();
  addTearDown(controller.dispose);
  final widgetTaps = <Object>[];
  final cellTaps = <Object>[];
  MzColumn column(Object id, double width, {MzColumnPin? pin}) => MzColumn(
    id: id,
    width: MzColumnWidth.fixed(width),
    pin: pin ?? MzColumnPin.none,
    text: mounted.contains(id) ? null : (_) => '$id',
    cellBuilder: mounted.contains(id)
        ? (_, _) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widgetTaps.add(id),
            child: Text('$id'),
          )
        : null,
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 600,
            height: 40,
            child: MzTable(
              delegate: const MzTableBuilderDelegate(rowCount: 1),
              header: null,
              itemExtent: 40,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              horizontalDetails: ScrollableDetails.horizontal(
                controller: scroll,
              ),
              gestures: MzTableGestures(
                onCellTap: (details) {
                  cellTaps.add(details.column!);
                  return .forwarded;
                },
              ),
              columns: [
                column(
                  'scrolledPast',
                  80,
                  pin: MzColumnPin.leadingWhenScrolledPast,
                ),
                for (var i = 0; i < 10; i++) column('b$i', 100),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  return (scroll, controller, widgetTaps, cellTaps);
}

void main() {
  // Scrolled by 150, column b1 (180..280) slides to 30..130, half under
  // the stuck scrolled-past cell (0..80).
  const scroll = 150.0;
  const underScrolledPast = Offset(50, 20);

  testWidgets(
    'a stuck painted scrolled-past cell hides the widget cell under it',
    (tester) async {
      final (bar, controller, widgetTaps, cellTaps) = await _pump(
        tester,
        mounted: {'b1'},
      );
      bar.jumpTo(scroll);
      await tester.pump();
      await tester.tapAt(underScrolledPast);
      await tester.pump(const Duration(milliseconds: 500));
      expect(widgetTaps, isEmpty);
      expect(cellTaps, ['scrolledPast']);
      expect(controller.cursor.value?.column, 'scrolledPast');
    },
  );

  testWidgets(
    'a stuck widget scrolled-past cell hides the painted cell under it',
    (tester) async {
      final (bar, controller, widgetTaps, cellTaps) = await _pump(
        tester,
        mounted: {'scrolledPast'},
      );
      bar.jumpTo(scroll);
      await tester.pump();
      await tester.tapAt(underScrolledPast);
      await tester.pump(const Duration(milliseconds: 500));
      expect(widgetTaps, ['scrolledPast']);
      expect(controller.cursor.value?.column, isNot('b1'));
    },
  );

  testWidgets('the visible part of a half-covered cell still takes taps', (
    tester,
  ) async {
    final (bar, controller, widgetTaps, cellTaps) = await _pump(
      tester,
      mounted: {'b1'},
    );
    bar.jumpTo(scroll);
    await tester.pump();
    await tester.tapAt(const Offset(110, 20));
    await tester.pump(const Duration(milliseconds: 500));
    expect(widgetTaps, ['b1']);
    expect(controller.cursor.value?.column, isNot('scrolledPast'));
  });

  testWidgets('tree disclosure hit test works for mouse, touch, and RTL', (
    tester,
  ) async {
    for (final dir in TextDirection.values) {
      var toggles = 0;
      await pumpApp(
        tester,
        SizedBox(
          width: 300,
          height: 120,
          child: MzTable(
            delegate: MzTableBuilderDelegate(
              rowCount: 2,
              rowKey: (i) => i,
              treeAt: (i) =>
                  MzTreeNode(depth: i, hasChildren: i == 0, expanded: true),
            ),
            tree: MzTableTree(
              column: 'a',
              onExpansionChanged: (_) => toggles++,
            ),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(150),
                text: (i) => 'n$i',
              ),
            ],
          ),
        ),
        direction: dir,
      );
      final row0 = renderRow(tester, dataRow(0));
      final row1 = renderRow(tester, dataRow(1));
      final x = dir == TextDirection.ltr ? 16.0 : row0.size.width - 16.0;
      await tester.tapAt(
        row0.localToGlobal(Offset(x, 15)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.tapAt(row0.localToGlobal(Offset(x, 15)));
      await tester.tapAt(
        row1.localToGlobal(Offset(x, 15)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(toggles, 2);
    }
  });

  testWidgets('fill handle hit test detects corner in LTR and RTL', (
    tester,
  ) async {
    for (final dir in TextDirection.values) {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        SizedBox(
          width: 300,
          height: 120,
          child: MzTable.builder(
            rowCount: 2,
            rowKey: (i) => i,
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(onFill: (_) {}),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(100),
                text: (i) => 'a$i',
              ),
              MzColumn(
                id: 'b',
                width: const MzColumnWidth.fixed(100),
                text: (i) => 'b$i',
              ),
            ],
          ),
        ),
        direction: dir,
      );
      controller.range.setRange(const MzCellRange(0, 'a', 0, 'a'));
      controller.cursor.focusCell(0, 'a');
      await tester.pump();
      final row = renderRow(tester, dataRow(0));
      final cell = row.cellRectOf('a')!;
      final corner = dir == TextDirection.ltr
          ? cell.bottomRight
          : cell.bottomLeft;
      expect(row.onFillHandle(corner), isTrue);
      expect(row.onFillHandle(const Offset(250, 5)), isFalse);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: row.localToGlobal(corner));
      await tester.pump();
      await mouse.removePointer();
      await tester.pump();
    }
  });

  testWidgets('custom row hover annotation tracks pointer enter and exit', (
    tester,
  ) async {
    await pumpApp(
      tester,
      SizedBox(
        width: 300,
        height: 120,
        child: MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: 1,
            rowKindAt: (_) => MzTableRowKind.custom,
            specialRowBuilder: (context, index, kind) => MzTableRow.cells(
              plan: MzSliverTable.planOf(context),
              cellText: (_) => 'Custom',
            ),
          ),
          columns: const [MzColumn(id: 'a', width: MzColumnWidth.fixed(120))],
        ),
      ),
    );
    final row = rowsOf(tester, role: MzTableRowRole.custom).single;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: row.localToGlobal(const Offset(40, 15)));
    await tester.pump();
    await mouse.moveTo(const Offset(299, 119));
    await tester.pump();
  });

  testWidgets(
    'painted-text row short-circuits widget hitTestChildren while preserving '
    'fill-handle and custom-row annotations',
    (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        SizedBox(
          width: 300,
          height: 120,
          child: MzTable.builder(
            rowCount: 2,
            rowKey: (i) => i,
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(onFill: (_) {}),
            columns: [
              MzColumn(
                id: 'a',
                pin: MzColumnPin.leading,
                width: const MzColumnWidth.fixed(100),
                text: (i) => 'a$i',
              ),
              MzColumn(
                id: 'b',
                width: const MzColumnWidth.fixed(100),
                text: (i) => 'b$i',
              ),
            ],
          ),
        ),
      );
      controller.range.setRange(const MzCellRange(0, 'a', 0, 'a'));
      controller.cursor.focusCell(0, 'a');
      await tester.pump();

      final row = renderRow(tester, dataRow(0));
      expect(row.firstChild, isNull);
      final cell = row.cellRectOf('a')!;
      final result = BoxHitTestResult();
      expect(row.hitTestChildren(result, position: cell.bottomRight), isFalse);
      // Fill handle cursor annotation was still added before the fast exit.
      expect(result.path, hasLength(1));

      final plainResult = BoxHitTestResult();
      expect(row.hitTestChildren(plainResult, position: cell.center), isFalse);
      expect(plainResult.path, isEmpty);
    },
  );
}
