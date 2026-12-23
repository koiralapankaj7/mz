import 'dart:async';
import 'dart:ui' show CheckedState;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_reordering.dart';
import 'package:mz_table/src/header/mz_header_drag.dart';
import 'package:mz_table/src/material/mz_material_filter_dialog.dart';
import 'package:mz_table/src/material/mz_material_table_slots.dart';
import 'package:mz_table/src/pinning/mz_strip_labels.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

void main() {
  testWidgets(
    'hot-toggling editing null <-> non-null with active cursor does not crash',
    (tester) async {
      final ctrl = MzTableController();
      addTearDown(ctrl.dispose);
      var allowEdit = false;
      late StateSetter setState;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setS) {
                setState = setS;
                return MzTable.builder(
                  rowCount: 5,
                  rowKey: (i) => 'r$i',
                  controller: ctrl,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'A$i',
                      editor: (c, cell, d) =>
                          MzCellTextEditor(cell: cell, draft: d),
                    ),
                  ],
                  editing: allowEdit ? MzTableEditing(onEdit: (_) {}) : null,
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
      setState(() => allowEdit = true);
      await tester.pump();
      ctrl.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 'r0',
        column: 'a',
        active: true,
      );
      await tester.pump();
      setState(() => allowEdit = false);
      await tester.pump();
      setState(() => allowEdit = true);
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('zero TextScaler does not divide by zero in wrapping cells', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(0)),
            child: SizedBox(
              width: 300,
              height: 300,
              child: MzTable.builder(
                rowCount: 3,
                itemExtent: 48,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(100),
                    maxLines: 3,
                    text: (i) => 'Line 1\nLine 2\nLine 3',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'merged cells use display order and solved regions for painting and keys',
    (tester) async {
      // 1. Keyboard navigation over reordered leading pin + merged body cell.
      final ctrl = MzTableController();
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 500,
              height: 300,
              child: MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                controller: ctrl,
                autofocus: true,
                navigation: const MzTableNavigation.cells(),
                columns: [
                  MzColumn(
                    id: 'b0',
                    title: 'B0',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'B0-$i',
                  ),
                  MzColumn(
                    id: 'b1',
                    title: 'B1',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'B1-$i',
                  ),
                  MzColumn(
                    id: 'l0',
                    title: 'L0',
                    pin: MzColumnPin.leading,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'L0-$i',
                  ),
                ],
                mergedCells: MzMergedCells(
                  columnSpan: (row, col) => row == 0 && col.id == 'b0' ? 2 : 1,
                ),
              ),
            ),
          ),
        ),
      );
      ctrl.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 0,
        column: 'l0',
        byKeyboard: true,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(ctrl.cursor.value?.column, equals('b0'));

      // 2. Pin-budget-released column must not merge across pin/body boundary.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 350,
              height: 200,
              child: MzTable.builder(
                rowCount: 2,
                pinning: const MzTablePinning(
                  budget: MzPinBudget(maxLeading: MzPinExtent.pixels(110)),
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    pin: MzColumnPin.leading,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'A$i',
                  ),
                  MzColumn(
                    id: 'b',
                    title: 'B',
                    pin: MzColumnPin.leading,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'B$i',
                  ),
                  MzColumn(
                    id: 'c',
                    title: 'C',
                    width: const MzColumnWidth.fixed(150),
                    text: (i) => 'C$i',
                  ),
                ],
                mergedCells: MzMergedCells(
                  columnSpan: (row, col) => row == 0 && col.id == 'a' ? 2 : 1,
                ),
              ),
            ),
          ),
        ),
      );
      final dataRow = tester
          .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
          .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
      expect(dataRow.debugCellRects['a']!.width, 100.0);
      expect(dataRow.debugCellRects['b'], isNotNull);

      // 3. Interleaved declared pins still allow adjacent body columns to span.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 350,
              height: 200,
              child: MzTable.builder(
                rowCount: 2,
                columns: [
                  MzColumn(
                    id: 'b1',
                    title: 'B1',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'B1-$i',
                  ),
                  MzColumn(
                    id: 'l1',
                    title: 'L1',
                    pin: MzColumnPin.leading,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'L1-$i',
                  ),
                  MzColumn(
                    id: 'b2',
                    title: 'B2',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'B2-$i',
                  ),
                ],
                mergedCells: MzMergedCells(
                  columnSpan: (row, col) => row == 0 && col.id == 'b1' ? 2 : 1,
                ),
              ),
            ),
          ),
        ),
      );
      final row3 = tester
          .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
          .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
      expect(row3.debugCellRects['b1']!.width, 200.0);
    },
  );

  testWidgets(
    'MzFilterRow arrow navigation visits scroll-area and sticky-pin columns',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 700,
              height: 300,
              child: MzTable.builder(
                rowCount: 2,
                filtering: MzTableFiltering(onChanged: (_) {}),
                columns: [
                  MzColumn(
                    id: 'lead',
                    title: 'Lead',
                    pin: MzColumnPin.leading,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$i',
                  ),
                  MzColumn(
                    id: 'lsa',
                    title: 'LSA',
                    pin: MzColumnPin.leadingScrollArea,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$i',
                  ),
                  MzColumn(
                    id: 'sp',
                    title: 'SP',
                    pin: MzColumnPin.leadingWhenScrolledPast,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$i',
                  ),
                  MzColumn(
                    id: 'body',
                    title: 'Body',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$i',
                  ),
                  MzColumn(
                    id: 'tsa',
                    title: 'TSA',
                    pin: MzColumnPin.trailingScrollArea,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$i',
                  ),
                  MzColumn(
                    id: 'trail',
                    title: 'Trail',
                    pin: MzColumnPin.trailing,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$i',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final editables = find.byType(EditableText);
      expect(editables, findsNWidgets(6));
      await tester.tap(editables.at(0));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus,
        equals(tester.widget<EditableText>(editables.at(1)).focusNode),
      );
    },
  );

  testWidgets(
    'tapping SliverAppBar outside MzSliverTable commits and closes text editor',
    (tester) async {
      final ctrl = MzTableController();
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                const SliverAppBar(
                  title: Text('Header Bar'),
                  expandedHeight: 80,
                ),
                MzSliverTable.builder(
                  rowCount: 5,
                  rowKey: (i) => i,
                  controller: ctrl,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(200),
                      text: (i) => 'Val $i',
                      editor: (c, cell, draft) =>
                          MzCellTextEditor(cell: cell, draft: draft),
                    ),
                  ],
                  editing: MzTableEditing(onEdit: (_) {}),
                ),
              ],
            ),
          ),
        ),
      );
      ctrl.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 0,
        column: 'a',
        active: true,
      );
      await tester.pumpAndSettle();
      expect(find.byType(MzCellTextEditor), findsOneWidget);
      await tester.tap(find.text('Header Bar'));
      await tester.pumpAndSettle();
      expect(find.byType(MzCellTextEditor), findsNothing);
    },
  );

  testWidgets('off-screen maintainHeaderState does not grow fixed header', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 300,
            child: MzTable.builder(
              rowCount: 3,
              header: const MzTableHeader(height: 40),
              columns: [
                MzColumn(
                  id: 'c0',
                  title: 'C0',
                  width: const MzColumnWidth.fixed(120),
                  headerBuilder: (ctx) => const Text('WidgetHdr'),
                  text: (i) => '$i',
                ),
                for (var k = 1; k <= 5; k++)
                  MzColumn(
                    id: 'c$k',
                    title: 'C$k',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => '$i',
                  ),
                MzColumn(
                  id: 'far',
                  title: 'Line 1\nLine 2\nLine 3\nLine 4\nLine 5\nLine 6',
                  headerMaxLines: 6,
                  maintainHeaderState: true,
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => '$i',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final headerRow = tester
        .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
        .firstWhere((r) => r.role == MzTableRowRole.header);
    expect(headerRow.size.height, 40.0);
    expect(headerRow.firstChild!.size.height, 40.0);
  });

  test('nested collapsible group hides open leaves when outer is closed', () {
    final plan = MzColumnPlan([
      const MzColumnGroup(
        id: 'outer',
        label: 'Outer',
        collapsible: true,
        expanded: false,
        children: [
          MzColumn(
            id: 'summary',
            title: 'Summary',
            groupShow: MzColumnGroupShow.closed,
          ),
          MzColumnGroup(
            id: 'inner',
            label: 'Inner',
            collapsible: true,
            children: [
              MzColumn(
                id: 'detail1',
                title: 'Detail 1',
                groupShow: MzColumnGroupShow.open,
              ),
              MzColumn(
                id: 'detail2',
                title: 'Detail 2',
                groupShow: MzColumnGroupShow.open,
              ),
            ],
          ),
        ],
      ),
    ]);
    expect(plan.leaves.map((c) => c.id).toList(), equals(['summary']));
  });

  testWidgets('cutCells skips stale onCut when clipboard clears mid-await', (
    tester,
  ) async {
    final setData = Completer<void>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            await setData.future;
            return null;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final ctrl = MzTableController();
    addTearDown(ctrl.dispose);
    var cuts = 0;
    var hasClipboard = true;
    late StateSetter setState;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setS) {
              setState = setS;
              return MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                controller: ctrl,
                autofocus: true,
                navigation: const MzTableNavigation.cells(),
                clipboard: hasClipboard
                    ? MzTableClipboard(onCut: (_) => cuts++)
                    : null,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'A$i',
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    ctrl.cursor.value = const MzCellPosition(
      row: 0,
      rowKey: 0,
      column: 'a',
      byKeyboard: true,
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    setState(() => hasClipboard = false);
    await tester.pump();
    setData.complete();
    await tester.pumpAndSettle();
    expect(cuts, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  group('Blind QA Round 2 regressions', () {
    testWidgets(
      'P0-1: simultaneous hasKeys + pinning toggle avoids disposed position',
      (tester) async {
        var on = true;
        late StateSetter set;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  set = setState;
                  return MzTable.builder(
                    rowCount: 5,
                    rowKey: (i) => i,
                    columns: [
                      MzColumn(
                        id: 'a',
                        title: 'A',
                        width: const MzColumnWidth.fixed(100),
                        pin: MzColumnPin.leadingScrollArea,
                        text: (i) => 'a$i',
                      ),
                      MzColumn(
                        id: 'b',
                        title: 'B',
                        width: const MzColumnWidth.fixed(300),
                        text: (i) => 'b$i',
                      ),
                    ],
                    pinning: on
                        ? const MzTablePinning(
                            leadingExtent: MzPinExtent.pixels(80),
                          )
                        : null,
                    navigation: on ? const MzTableNavigation.cells() : null,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        set(() => on = false);
        await tester.pumpAndSettle();
        set(() => on = true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P0-2: shrinking rowCount mid-fill-drag does not throw RangeError',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var count = 8;
        late StateSetter set;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  set = setState;
                  return SizedBox(
                    width: 400,
                    height: 500,
                    child: MzTable.builder(
                      rowCount: count,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      controller: ctrl,
                      autofocus: true,
                      navigation: const MzTableNavigation.cells(),
                      selection: const MzTableSelection.cells(),
                      editing: MzTableEditing(onFill: (_) {}),
                      columns: [
                        MzColumn(
                          id: 'a',
                          title: 'A',
                          width: const MzColumnWidth.fixed(150),
                          text: (i) => 'a$i',
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'a',
        );
        ctrl.range.setRange(const MzCellRange.cell(0, 'a'));
        await tester.pump();
        final row0 = tester
            .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
            .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
        final local = row0.cellRectOf('a')!.bottomRight - const Offset(2, 2);
        final start = row0.localToGlobal(local);
        final g = await tester.startGesture(start);
        await g.moveTo(start + const Offset(0, 200));
        await tester.pump();
        set(() => count = 2);
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P0-3: pasteCells catches PlatformException from denied clipboard',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.getData') {
                throw PlatformException(code: 'denied', message: 'No perm');
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                controller: ctrl,
                autofocus: true,
                navigation: const MzTableNavigation.cells(),
                clipboard: MzTableClipboard(onPaste: (_) {}),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'a$i',
                  ),
                ],
              ),
            ),
          ),
        );
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'a',
          byKeyboard: true,
        );
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'P0-4 & P2-1: narrow/deep tree widget cell avoids overflow & uses RTL pad',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Directionality(
                textDirection: TextDirection.rtl,
                child: SizedBox(
                  width: 300,
                  height: 300,
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    treeAt: (i) => MzTreeNode(
                      depth: i == 0 ? 1 : 5,
                      hasChildren: true,
                      expanded: false,
                    ),
                    columns: [
                      MzColumn(
                        id: 'name',
                        title: 'Name',
                        width: const MzColumnWidth.fixed(100),
                        cellStyle: const MzCellStyle(
                          padding: EdgeInsetsDirectional.only(
                            start: 30,
                            end: 4,
                          ),
                        ),
                        cellBuilder: (_, cell) => Text('Row ${cell.row}'),
                      ),
                    ],
                    tree: MzTableTree(indent: 20, onExpansionChanged: (_) {}),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final paddings = tester
            .widgetList<Padding>(find.byType(Padding))
            .where((p) => p.padding is EdgeInsetsDirectional)
            .map((p) => (p.padding as EdgeInsetsDirectional).start)
            .toList();
        expect(paddings, contains(moreOrLessEquals(50)));
      },
    );

    testWidgets(
      'P0-5: MzCellDateEditor stops re-opening on validation refusal',
      (tester) async {
        var pickerOpens = 0;
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTableSlots(
                showDatePicker: (context, details) async {
                  pickerOpens++;
                  return DateTime(2026, 5);
                },
                child: MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  controller: ctrl,
                  autofocus: true,
                  navigation: const MzTableNavigation.cells(),
                  editing: MzTableEditing(
                    validate: (_, _, _) => const MzValidation.error('Bad date'),
                    onEdit: (_) {},
                  ),
                  columns: [
                    MzColumn(
                      id: 'd',
                      title: 'Date',
                      width: const MzColumnWidth.fixed(140),
                      type: MzColumnType.date(
                        value: (_) => DateTime(2026),
                        editable: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'd',
          active: true,
        );
        await tester.pumpAndSettle();
        expect(pickerOpens, 1);
      },
    );

    test(
      'P0-6: width solve avoids double-counting released/minimized fractions',
      () {
        final planA = MzColumnPlan(
          [
            const MzColumn(
              id: 'a',
              title: 'A',
              width: MzColumnWidth.fixed(100),
              pin: MzColumnPin.leading,
            ),
            const MzColumn(
              id: 'b',
              title: 'B',
              width: MzColumnWidth.fraction(0.5),
              pin: MzColumnPin.leading,
            ),
            const MzColumn(
              id: 'c',
              title: 'C',
              width: MzColumnWidth.fixed(100),
            ),
          ],
          pinning: const MzTablePinning(
            budget: MzPinBudget(minBody: MzPinExtent.pixels(250)),
          ),
        );
        final solA = planA.solve(400);
        expect(solA.bodyContentWidth, 250.0);

        final planB = MzColumnPlan([
          const MzColumn(
            id: 'a',
            title: 'A',
            width: MzColumnWidth.fraction(0.5),
            minimized: true,
          ),
          const MzColumn(id: 'b', title: 'B', width: MzColumnWidth.fixed(100)),
        ]);
        final solB = planB.solve(400);
        expect(solB.widthById['a'], 44.0);
        expect(solB.bodyContentWidth, 144.0);
      },
    );

    testWidgets(
      'P1-1: fill handle on merged cell (columnSpan > 1) can be dragged',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final fills = <MzCellFill>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 4,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  controller: ctrl,
                  autofocus: true,
                  navigation: const MzTableNavigation.cells(),
                  selection: const MzTableSelection.cells(),
                  editing: MzTableEditing(onFill: fills.add),
                  mergedCells: MzMergedCells(
                    columnSpan: (r, col) => col.id == 'a' ? 2 : 1,
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'a$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'b$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'a',
        );
        ctrl.range.setRange(const MzCellRange.cell(0, 'a'));
        await tester.pump();
        final row0 = tester
            .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
            .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
        final local = row0.cellRectOf('a')!.bottomRight - const Offset(2, 2);
        final start = row0.localToGlobal(local);
        final g = await tester.startGesture(start);
        await g.moveTo(start + const Offset(0, 80));
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();
        expect(fills, isNotEmpty);
      },
    );

    testWidgets(
      'P1-2: tree default disclosure skips MzRowReordering handle column',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  treeAt: (_) => const MzTreeNode(
                    depth: 0,
                    hasChildren: true,
                    expanded: false,
                  ),
                  tree: MzTableTree(onExpansionChanged: (_) {}),
                  rowReordering: MzRowReordering(
                    pickup: MzRowPickup.handle,
                    onReorder: (_) {},
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      title: 'Name',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'Row $i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final row = tester
            .widgetList<RawMzTableRow>(find.byType(RawMzTableRow))
            .firstWhere((r) => r.role == MzTableRowRole.data);
        expect(row.disclosure?.column, 'name');
      },
    );

    testWidgets(
      'P1-3: Ctrl+V paste in row focus mode works with leading checkbox column',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.getData') {
                return <String, dynamic>{'text': 'X\tY'};
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final pasted = <MzCellPaste>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                controller: ctrl,
                autofocus: true,
                navigation: const MzTableNavigation.rows(),
                selection: MzTableSelection.rows(
                  selected: MzSelectedRows.none,
                  onChanged: (_) {},
                  checkboxColumn: const MzCheckboxColumn(),
                ),
                clipboard: MzTableClipboard(onPaste: pasted.add),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'a$i',
                  ),
                  MzColumn(
                    id: 'b',
                    title: 'B',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'b$i',
                  ),
                ],
              ),
            ),
          ),
        );
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'a',
          byKeyboard: true,
        );
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(pasted, hasLength(1));
        expect(pasted.first.column, 'a');
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'P1-4: collapsibleBody collapsed by trailing pin restores on tap',
      (tester) async {
        var tWidth = 756.0;
        double? floor = 44;
        late StateSetter set;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  set = setState;
                  return SizedBox(
                    width: 800,
                    height: 300,
                    child: MzTable.builder(
                      rowCount: 3,
                      rowKey: (i) => i,
                      pinning: MzTablePinning(
                        budget: MzPinBudget(
                          minBody: const MzPinExtent.pixels(300),
                          collapsibleBody: true,
                          bodyFloor: floor,
                        ),
                      ),
                      columnResizing: MzColumnResizing(
                        behavior: MzResizeBehavior.chain,
                        onResize: (e) {
                          if (e is! MzColumnResizeEnd) return;
                          set(() {
                            if (e.widths.containsKey('t1')) {
                              tWidth = e.widths['t1']!;
                            }
                            floor = e.bodyFloor;
                          });
                        },
                      ),
                      columns: [
                        MzColumn(
                          id: 'body',
                          title: 'Body',
                          width: const MzColumnWidth.fixed(400),
                          text: (i) => 'b$i',
                        ),
                        MzColumn(
                          id: 't1',
                          title: 'T1',
                          pin: MzColumnPin.trailing,
                          width: MzColumnWidth.resizable(
                            tWidth,
                            minExtent: 80,
                            maxExtent: 760,
                          ),
                          text: (i) => 't$i',
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final collapsed = find.byType(MzCollapsedBody);
        expect(collapsed, findsOneWidget);
        await tester.tap(
          find.descendant(
            of: collapsed,
            matching: find.byType(GestureDetector),
          ),
        );
        await tester.pumpAndSettle();
        expect(tWidth, closeTo(500.0, 1.0));
        expect(floor, isNull);
      },
    );

    test('P1-5: mzCanReorder uses resolved solution.pinById for sameSection/sameGroup', () {
      const a = MzColumn(
        id: 'a',
        title: 'A',
        width: MzColumnWidth.fixed(150),
        pin: MzColumnPin.leading,
      );
      const b = MzColumn(
        id: 'b',
        title: 'B',
        width: MzColumnWidth.fixed(150),
        pin: MzColumnPin.leading,
      );
      const c = MzColumn(id: 'c', title: 'C', width: MzColumnWidth.fixed(150));
      final plan = MzColumnPlan(
        [a, b, c],
        pinning: const MzTablePinning(
          budget: MzPinBudget(minBody: MzPinExtent.pixels(250)),
        ),
      );
      final solution = plan.solve(400);
      expect(
        mzCanReorder(plan, solution, a, b, MzColumnReorderBehavior.sameSection),
        isFalse,
      );
      expect(
        mzCanReorder(plan, solution, b, c, MzColumnReorderBehavior.sameSection),
        isTrue,
      );
    });

    testWidgets(
      'P1-6: toggling columnResizing to null mid-drag resets preview width',
      (tester) async {
        var resizingOn = true;
        late StateSetter set;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  set = setState;
                  return SizedBox(
                    width: 400,
                    height: 300,
                    child: MzTable.builder(
                      rowCount: 3,
                      rowKey: (i) => i,
                      columnResizing: resizingOn
                          ? MzColumnResizing(onResize: (_) {})
                          : null,
                      columns: [
                        MzColumn(
                          id: 'a',
                          title: 'A',
                          width: const MzColumnWidth.resizable(100),
                          text: (i) => 'a$i',
                        ),
                        MzColumn(
                          id: 'b',
                          title: 'B',
                          width: const MzColumnWidth.fixed(100),
                          text: (i) => 'b$i',
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        final g = await tester.startGesture(
          const Offset(100, 20),
          kind: PointerDeviceKind.mouse,
        );
        await g.moveBy(const Offset(60, 0));
        await tester.pump();
        set(() => resizingOn = false);
        await tester.pumpAndSettle();
        await g.up();
        await tester.pumpAndSettle();
        final row = tester
            .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
            .firstWhere((r) => r.role == MzTableRowRole.data);
        expect(row.cellRectOf('a')!.width, closeTo(100.0, 0.5));
      },
    );

    testWidgets(
      'P1-7: MzColumnWidth.fit re-samples off-screen rows on TextScaler change',
      (tester) async {
        var scale = 1.0;
        late StateSetter set;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  set = setState;
                  return MediaQuery(
                    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                    child: SizedBox(
                      width: 600,
                      height: 300,
                      child: MzTableTheme(
                        data: const MzTableThemeData(
                          dataRowHeight: 80,
                          headerTheme: MzTableRowThemeData(height: 80),
                        ),
                        child: MzTable.builder(
                          rowCount: 30,
                          rowKey: (i) => i,
                          columns: [
                            MzColumn(
                              id: 'a',
                              title: 'A',
                              width: const MzColumnWidth.fit(
                                minExtent: 40,
                                maxExtent: 5000,
                              ),
                              text: (i) => i == 25 ? 'W' * 55 : 'x',
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        double widthNow() => tester
            .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
            .firstWhere((r) => r.role == MzTableRowRole.data)
            .solution!
            .widthById['a']!;
        final w1 = widthNow();
        set(() => scale = 0.5);
        await tester.pumpAndSettle();
        final w2 = widthNow();
        expect(w2, lessThan(w1 * 0.7));
      },
    );

    test('P1-8: MzColumnPlan.displayLeaves reflects preview order changes', () {
      final preview = ValueNotifier<MzColumnPreview?>(null);
      addTearDown(preview.dispose);
      final plan = MzColumnPlan.previewed(const [
        MzColumn(id: 'a', title: 'A'),
        MzColumn(id: 'b', title: 'B'),
      ], preview: preview);
      expect(plan.displayLeaves.map((c) => c.id), ['a', 'b']);
      preview.value = const MzColumnPreview(order: ['b', 'a']);
      expect(plan.displayLeaves.map((c) => c.id), ['b', 'a']);
    });

    test(
      'P1-9: mzShownRanges matches merged cells when pin budget releases col',
      () {
        final delegate = MzTableBuilderDelegate(rowCount: 2, rowKey: (i) => i);
        final plan = MzColumnPlan(
          const [
            MzColumn(
              id: 'a',
              title: 'A',
              width: MzColumnWidth.fixed(150),
              pin: MzColumnPin.leading,
            ),
            MzColumn(
              id: 'b',
              title: 'B',
              width: MzColumnWidth.fixed(150),
              pin: MzColumnPin.leading,
            ),
            MzColumn(id: 'c', title: 'C', width: MzColumnWidth.fixed(150)),
          ],
          pinning: const MzTablePinning(
            budget: MzPinBudget(minBody: MzPinExtent.pixels(250)),
          ),
        );
        final merged = MzMergedCells(
          columnSpan: (r, col) => col.id == 'a' ? 2 : 1,
        );
        final geom = MzCellGeometry.maybeOf(merged, delegate, plan)!;
        final solution = plan.solve(400);
        final shown = mzShownRanges(
          const [MzCellRange.cell(0, 'a')],
          2,
          geom,
          solution,
        );
        expect(shown, const [MzCellRange.cell(0, 'a')]);
      },
    );

    testWidgets('P1-10: overflow tooltip shows staged editing.pending text', (
      tester,
    ) async {
      const longPending =
          'A very long staged pending value that definitely overflows';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 200,
              child: MzTable.builder(
                rowCount: 2,
                rowKey: (i) => i,
                editing: MzTableEditing(
                  pending: const {
                    0: {'a': longPending},
                  },
                  onEdit: (_) {},
                ),
                tooltips: const MzCellTooltips(overflow: true),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(60),
                    text: (_) => 'Short',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final row0 = tester
          .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
          .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
      final center = row0.localToGlobal(row0.cellRectOf('a')!.center);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      await mouse.moveTo(center);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text(longPending), findsOneWidget);
    });

    test(
      'P2-2: mzResolveFlex clamps lastFree flex col to [minExtent, maxExtent]',
      () {
        final plan = MzColumnPlan(const [
          MzColumn(id: 'a', title: 'A', width: MzColumnWidth.fixed(49.6)),
          MzColumn(
            id: 'b',
            title: 'B',
            width: MzColumnWidth.flex(minExtent: 50, maxExtent: 50),
          ),
        ]);
        final sol = plan.solve(100);
        expect(sol.widthById['b'], inInclusiveRange(50.0, 50.0));
      },
    );

    test(
      'P2-3: mzParseTsv preserves standalone and final-row quoted empty cell',
      () {
        expect(mzParseTsv('""'), [
          [''],
        ]);
        expect(mzParseTsv('a\n""'), [
          ['a'],
          [''],
        ]);
      },
    );

    testWidgets(
      'P2-4: resize handle avoids resizeColumn cursor in touch-only zone',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => i,
                  columnResizing: MzColumnResizing(onResize: (_) {}),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.resizable(100),
                      text: (i) => 'a$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'b$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          pointer: 1,
        );
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await tester.pump();
        // 18px inside trailing edge of 100px col 'a' -> x=82 (touch-only).
        await mouse.moveTo(const Offset(82, 20));
        await tester.pump();
        expect(
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
          isNot(SystemMouseCursors.resizeColumn),
        );
        // 2px inside edge -> x = 98 (active mouse zone).
        await mouse.moveTo(const Offset(98, 20));
        await tester.pump();
        expect(
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
          SystemMouseCursors.resizeColumn,
        );
      },
    );
  });

  group('Blind QA Round 3 regressions', () {
    test(
      'P0-1: flex solve terminates on infinity/NaN and unbounded scroll cap',
      () {
        final scrollPlan = MzColumnPlan(
          const [
            MzColumn(
              id: 'a',
              title: 'A',
              pin: MzColumnPin.leadingScrollArea,
              width: MzColumnWidth.flex(),
            ),
            MzColumn(id: 'b', title: 'B', width: MzColumnWidth.fixed(100)),
          ],
          pinning: const MzTablePinning(
            leadingExtent: MzPinExtent.pixels(double.infinity),
          ),
        );
        final sol1 = scrollPlan.solve(600);
        expect(sol1.widthById['a']!.isFinite, isTrue);

        final flexPlan = MzColumnPlan(const [
          MzColumn(
            id: 'a',
            title: 'A',
            width: MzColumnWidth.flex(minExtent: 40),
          ),
        ]);
        expect(flexPlan.solve(double.infinity).widthById['a'], 40.0);
        expect(flexPlan.solve(double.nan).widthById['a'], 40.0);
      },
    );

    testWidgets(
      'P0-2: header arrow nav works on empty table and ignores row 0 merges',
      (tester) async {
        final emptyCtrl = MzTableController();
        addTearDown(emptyCtrl.dispose);
        final items = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable.builder(
                rowCount: items.length,
                rowKey: (i) => items[i],
                controller: emptyCtrl,
                autofocus: true,
                navigation: MzTableNavigation.cells(
                  canActivate: (c) => items[c.row].isNotEmpty,
                ),
                mergedCells: MzMergedCells(
                  columnSpan: (r, col) => items[r] == 'wide' ? 2 : 1,
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => items[i],
                  ),
                  MzColumn(
                    id: 'b',
                    title: 'B',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => items[i],
                  ),
                  MzColumn(
                    id: 'c',
                    title: 'C',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => items[i],
                  ),
                ],
              ),
            ),
          ),
        );
        emptyCtrl.cursor.value = const MzCellPosition.header(
          column: 'a',
          byKeyboard: true,
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(emptyCtrl.cursor.value?.column, 'b');
        expect(tester.takeException(), isNull);

        // Non-empty table where row 0 merges 'a' across 'b'.
        final mergedCtrl = MzTableController();
        addTearDown(mergedCtrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable.builder(
                rowCount: 2,
                rowKey: (i) => i,
                controller: mergedCtrl,
                autofocus: true,
                navigation: const MzTableNavigation.cells(),
                mergedCells: MzMergedCells(
                  columnSpan: (r, col) => r == 0 && col.id == 'a' ? 2 : 1,
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'a$i',
                  ),
                  MzColumn(
                    id: 'b',
                    title: 'B',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'b$i',
                  ),
                  MzColumn(
                    id: 'c',
                    title: 'C',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'c$i',
                  ),
                ],
              ),
            ),
          ),
        );
        mergedCtrl.cursor.value = const MzCellPosition.header(
          column: 'a',
          byKeyboard: true,
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(mergedCtrl.cursor.value?.column, 'b');
      },
    );

    testWidgets(
      'P0-3: mzCollapsedBody does not overflow on short height with long label',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 110,
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    pinning: const MzTablePinning(
                      budget: MzPinBudget(
                        minBody: MzPinExtent.pixels(120),
                        collapsibleBody: true,
                        bodyFloor: 44,
                      ),
                    ),
                    columnResizing: MzColumnResizing(
                      behavior: MzResizeBehavior.chain,
                      onResize: (_) {},
                    ),
                    columns: [
                      MzColumn(
                        id: 'lead',
                        title: 'Lead',
                        pin: MzColumnPin.leading,
                        width: const MzColumnWidth.resizable(
                          256,
                          minExtent: 80,
                          maxExtent: 280,
                        ),
                        text: (i) => 'l$i',
                      ),
                      MzColumn(
                        id: 'body',
                        title:
                            'Very Long Body Column Description That Overflows',
                        width: const MzColumnWidth.fixed(200),
                        text: (i) => 'b$i',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P1-1: restoreBody restores collapsed body with 2+ trailing pinned cols',
      (tester) async {
        final events = <MzColumnResizeEnd>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 444,
                  height: 300,
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    pinning: const MzTablePinning(
                      budget: MzPinBudget(
                        minBody: MzPinExtent.pixels(200),
                        collapsibleBody: true,
                        bodyFloor: 44,
                      ),
                    ),
                    columnResizing: MzColumnResizing(
                      behavior: MzResizeBehavior.chain,
                      onResize: (e) {
                        if (e is MzColumnResizeEnd) events.add(e);
                      },
                    ),
                    columns: [
                      MzColumn(
                        id: 'body',
                        title: 'Body',
                        width: const MzColumnWidth.fixed(300),
                        text: (i) => 'b$i',
                      ),
                      MzColumn(
                        id: 't0',
                        title: 'T0',
                        pin: MzColumnPin.trailing,
                        width: const MzColumnWidth.resizable(
                          200,
                          minExtent: 60,
                          maxExtent: 400,
                        ),
                        text: (i) => 't0-$i',
                      ),
                      MzColumn(
                        id: 't1',
                        title: 'T1',
                        pin: MzColumnPin.trailing,
                        width: const MzColumnWidth.resizable(
                          200,
                          minExtent: 60,
                          maxExtent: 400,
                        ),
                        text: (i) => 't1-$i',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final collapsed = find.byType(MzCollapsedBody);
        await tester.tap(
          find.descendant(
            of: collapsed,
            matching: find.byType(GestureDetector),
          ),
        );
        await tester.pumpAndSettle();
        expect(events, hasLength(1));
        expect(events.single.bodyFloor, isNull);
      },
    );

    testWidgets(
      'P1-2: column reorder feedback shows sorted header instead of blank box',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  sorting: MzTableSorting(
                    sortKeys: const [MzSortKey('a')],
                    onSort: (_) {},
                  ),
                  columnReordering: MzColumnReordering(onReorder: (_) {}),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'Alpha',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'a$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'Beta',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'b$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final g = await tester.startGesture(
          const Offset(75, 24),
          kind: PointerDeviceKind.mouse,
        );
        await g.moveBy(const Offset(40, 0));
        await tester.pump();
        final feedback = tester.widget<MzHeaderDragFeedback>(
          find.byType(MzHeaderDragFeedback),
        );
        expect(feedback.child, isNot(isA<SizedBox>()));
        await g.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'P1-3: openStripIn uses fresh columnPlan without spurious sibling resize',
      (tester) async {
        final resizes = <MzColumnResizeEvent>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 500,
                  height: 300,
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    pinning: const MzTablePinning(
                      budget: MzPinBudget(
                        maxLeading: MzPinExtent.pixels(230),
                        minimizeFirst: true,
                      ),
                    ),
                    columnResizing: MzColumnResizing(onResize: resizes.add),
                    columns: [
                      MzColumn(
                        id: 'a',
                        title: 'A',
                        pin: MzColumnPin.leading,
                        width: const MzColumnWidth.resizable(
                          100,
                          minExtent: 60,
                        ),
                        actions: const {MzColumnAction.resize},
                        text: (i) => 'a$i',
                      ),
                      MzColumn(
                        id: 'b',
                        title: 'B',
                        pin: MzColumnPin.leading,
                        width: const MzColumnWidth.resizable(80, minExtent: 60),
                        text: (i) => 'b$i',
                      ),
                      MzColumn(
                        id: 'c',
                        title: 'C',
                        pin: MzColumnPin.leading,
                        width: const MzColumnWidth.resizable(80, minExtent: 60),
                        text: (i) => 'c$i',
                      ),
                      MzColumn(
                        id: 'd',
                        title: 'D',
                        width: const MzColumnWidth.fixed(200),
                        text: (i) => 'd$i',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Tap strip of 'c' (at x = 100 + 80 + 22 = 202, y = 20).
        await tester.tapAt(const Offset(202, 20));
        await tester.pumpAndSettle();
        expect(resizes, isEmpty);
      },
    );

    testWidgets(
      'P1-4: mzShowMaterialFilterBox keeps live state for set & boolean inputs',
      (tester) async {
        final reported = <MzColumnFilterInput>[];
        await tester.pumpWidget(
          MaterialApp(
            home: MzMaterialTableTheme(
              child: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () {
                      unawaited(
                        mzShowMaterialFilterBox(
                          context,
                          MzColumnFilterField(
                            column: const MzColumn(
                              id: 'status',
                              title: 'Status',
                            ),
                            kind: MzFilterInputKind.set,
                            input: null,
                            onChanged: reported.add,
                            values: () => const ['Open', 'Closed', 'Pending'],
                            label: 'Status',
                          ),
                        ),
                      );
                    },
                    child: const Text('OpenFilter'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('OpenFilter'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MzFilterSetInput));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Closed').last);
        await tester.pumpAndSettle();
        expect(reported.last.values, {'Pending'});
      },
    );

    testWidgets(
      'P1-5: group row with all-aggregate columns keeps checkbox & aggregates',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable(
                  delegate: MzTableBuilderDelegate(
                    rowCount: 2,
                    rowKey: (i) => i,
                    rowKindAt: (i) => i == 0
                        ? const MzTableRowKind.group(level: 0)
                        : MzTableRowKind.row,
                    groupAt: (i) => i == 0
                        ? const MzTableGroup(
                            key: 'g1',
                            columnId: 'qty',
                            value: 'Group 1',
                            depth: 0,
                            count: 1,
                            collapsed: false,
                            aggregates: {'qty': 42, 'price': 999},
                          )
                        : null,
                  ),
                  grouping: const MzTableGrouping(),
                  selection: MzTableSelection.rows(
                    selected: MzSelectedRows.none,
                    onChanged: (_) {},
                    checkboxColumn: const MzCheckboxColumn(),
                  ),
                  columns: [
                    MzColumn(
                      id: 'qty',
                      title: 'Qty',
                      width: const MzColumnWidth.fixed(120),
                      aggregate: MzAggregate.sum,
                      text: (i) => '$i',
                    ),
                    MzColumn(
                      id: 'price',
                      title: 'Price',
                      width: const MzColumnWidth.fixed(120),
                      aggregate: MzAggregate.sum,
                      text: (i) => '$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final groupRow = tester
            .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
            .firstWhere((r) => r.role == MzTableRowRole.group);
        expect(groupRow.debugCellTexts.keys, containsAll(['qty', 'price']));
        expect(groupRow.debugCellTexts['price'], '999');
      },
    );

    testWidgets(
      'P1-6: filter row ArrowUp respects header:false & ArrowDown skips '
      'disabled',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => 'r$i',
                  controller: ctrl,
                  navigation: const MzTableNavigation.cells(header: false),
                  filtering: MzTableFiltering(onChanged: (_) {}),
                  style: MzTableStyle(
                    row: (i) =>
                        i == 0 ? const MzRowStyle(enabled: false) : null,
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'a$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(EditableText));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(ctrl.cursor.value?.isHeader ?? false, isFalse);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(ctrl.cursor.value?.row, 1);
      },
    );

    test('P2-1: mzHeaderMetricsOf matches MzColumnPlan on nested groups', () {
      const columnsA = [
        MzColumnGroup(
          id: 'outer',
          label: 'Outer',
          collapsible: true,
          expanded: false,
          children: [
            MzColumn(
              id: 'x',
              title: 'X',
              groupShow: MzColumnGroupShow.closed,
              headerExtent: 40,
            ),
            MzColumnGroup(
              id: 'inner',
              label: 'Inner',
              collapsible: true,
              children: [
                MzColumn(
                  id: 'y',
                  title: 'Y',
                  groupShow: MzColumnGroupShow.open,
                  headerExtent: 120,
                ),
              ],
            ),
          ],
        ),
      ];
      final planA = MzColumnPlan(columnsA);
      expect(mzHeaderMetricsOf(columnsA), (
        headerExtent: planA.headerExtent,
        bandDepth: planA.bandDepth,
      ));
    });

    test(
      'P2-2: MzColumnSolution.columnAt returns null in negative overscroll',
      () {
        final sol = MzColumnPlan(const [
          MzColumn(id: 'a', title: 'A', width: MzColumnWidth.fixed(100)),
          MzColumn(id: 'b', title: 'B', width: MzColumnWidth.fixed(100)),
        ]).solve(150);
        expect(sol.columnAt(10, scroll: -50), isNull);
      },
    );

    testWidgets(
      'P2-3: MzCellRangeChange.widened matches ranges count on multi-range',
      (tester) async {
        final events = <MzCellRangeChange>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 4,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  navigation: const MzTableNavigation.cells(),
                  selection: MzTableSelection.cells(onRangeChanged: events.add),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'a$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'b$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final row0 = tester
            .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
            .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
        final row2 = tester
            .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
            .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 2);
        await tester.tapAt(row0.localToGlobal(row0.cellRectOf('a')!.center));
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.tapAt(row2.localToGlobal(row2.cellRectOf('b')!.center));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(events.last.ranges, hasLength(2));
        expect(events.last.widened, hasLength(2));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'P2 A11y: read-only MzTableGroupPanel omits reorder Draggable & actions',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: MzTableGroupPanel(
                columns: [
                  MzColumn(id: 'a', title: 'A'),
                  MzColumn(id: 'b', title: 'B'),
                ],
                grouping: MzTableGrouping(groupedColumns: ['a', 'b']),
              ),
            ),
          ),
        );
        expect(find.byType(Draggable<Object>), findsNothing);
      },
    );
  });

  group('Blind QA Round 4 regressions', () {
    testWidgets(
      'P0-1: enabling rowSwiping dynamically does not leak listener or crash '
      'after scroll + swipe',
      (tester) async {
        var swipingOn = false;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    return MzTable.builder(
                      rowCount: 30,
                      rowKey: (i) => 'r$i',
                      columns: [
                        MzColumn(
                          id: 'a',
                          title: 'A',
                          width: const MzColumnWidth.fixed(150),
                          text: (r) => 'a$r',
                        ),
                        MzColumn(
                          id: 'b',
                          title: 'B',
                          width: const MzColumnWidth.fixed(150),
                          text: (r) => 'b$r',
                        ),
                      ],
                      rowSwiping: swipingOn
                          ? MzRowSwiping(
                              end: [
                                MzSwipeAction(
                                  label: 'Delete',
                                  onPressed: (_) {},
                                ),
                              ],
                            )
                          : null,
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        rebuild(() => swipingOn = true);
        await tester.pumpAndSettle();
        await tester.drag(find.byType(MzTable), const Offset(0, -1000));
        await tester.pumpAndSettle();
        await tester.dragFrom(const Offset(250, 70), const Offset(-120, 0));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // Disabling rowSwiping also cleans up cleanly.
        rebuild(() => swipingOn = false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P0-2: deleting edited row while MzCellTextEditor validation error '
      'portal is open does not crash',
      (tester) async {
        var rows = ['r0', 'r1', 'r2'];
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: Scaffold(
              body: SizedBox(
                width: 800,
                height: 600,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    return MzTable.builder(
                      rowCount: rows.length,
                      rowKey: (i) => rows[i],
                      columns: [
                        MzColumn(
                          id: 'a',
                          title: 'A',
                          width: const MzColumnWidth.fixed(150),
                          text: (r) => rows[r],
                          editor: (c, cell, d) =>
                              MzCellTextEditor(cell: cell, draft: d),
                          validate: (row, v) => (v as String?)?.isEmpty ?? true
                              ? 'Required'
                              : null,
                        ),
                      ],
                      navigation: const MzTableNavigation.cells(),
                      editing: MzTableEditing(onEdit: (_) {}),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(60, 70));
        await tester.pump();
        await tester.tapAt(const Offset(60, 70));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), '');
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.text('Required'), findsOneWidget);

        rebuild(() => rows = ['r1', 'r2']);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Required'), findsNothing);
      },
    );

    testWidgets(
      'P0-3: shrinkWrap MzTable with emptyBuilder and 0 rows in unbounded '
      'vertical parent renders without infinite constraints error',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: Scaffold(
              body: SingleChildScrollView(
                child: MzTable.builder(
                  shrinkWrap: true,
                  rowCount: 0,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(120),
                      text: (r) => '$r',
                    ),
                  ],
                  emptyBuilder: (_) => const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No rows'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('No rows'), findsOneWidget);
      },
    );

    testWidgets(
      'P0-4: Material date filter _pickDates handles reversed and out-of-range '
      'dates without assertion',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 1,
                  columns: [
                    MzColumn(
                      id: 'd',
                      title: 'Date',
                      width: const MzColumnWidth.fixed(220),
                      text: (r) => '2025-05-01',
                    ),
                  ],
                  filtering: MzTableFiltering(
                    inputs: {
                      'd': MzColumnFilterInput(
                        columnId: 'd',
                        min: DateTime(2025, 12),
                        max: DateTime(1850),
                      ),
                    },
                    inputFor: (_) => MzFilterInputKind.date,
                    onChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.date_range));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P0-5: MzTablePager does not overflow at 320px width with 2.0x textScale',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 480),
                textScaler: TextScaler.linear(2),
              ),
              child: Scaffold(
                body: SizedBox(
                  width: 320,
                  child: MzTablePager(
                    page: 0,
                    pageSize: 25,
                    totalRows: 1000,
                    pageSizes: const [10, 25, 50, 100],
                    onPageChanged: (_) {},
                    onPageSizeChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P1-1: MzTablePager keyboard focus handoff works on 2-page table',
      (tester) async {
        var page = 0;
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => MzTablePager(
                  page: page,
                  pageSize: 10,
                  totalRows: 20,
                  onPageChanged: (p) => setState(() => page = p),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        FocusManager.instance.rootScope.traversalDescendants
            .firstWhere(
              (n) =>
                  n.context != null &&
                  find
                      .descendant(
                        of: find.byElementPredicate((e) => e == n.context),
                        matching: find.byIcon(Icons.chevron_right),
                      )
                      .evaluate()
                      .isNotEmpty,
            )
            .requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(page, 1);

        final prevNode = FocusManager.instance.rootScope.traversalDescendants
            .firstWhere(
              (n) =>
                  n.context != null &&
                  find
                      .descendant(
                        of: find.byElementPredicate((e) => e == n.context),
                        matching: find.byIcon(Icons.chevron_left),
                      )
                      .evaluate()
                      .isNotEmpty,
            );
        expect(prevNode.hasPrimaryFocus, isTrue);
      },
    );

    test('P1-2: MzSpanColumnWidth uses clampedInitial for resizable parts', () {
      const colWidth = MzColumnWidth.resizable(
        500,
        minExtent: 50,
        maxExtent: 100,
      );
      const spanWidth = MzColumnWidth.span([colWidth]);
      final sol = MzColumnPlan(const [
        MzColumn(id: 'a', title: 'A', width: colWidth),
        MzColumn(id: 's', title: 'S', width: spanWidth),
      ]).solve(800);
      expect(sol.widthById['a'], 100.0);
      expect(sol.widthById['s'], 100.0);
    });

    test(
      'P2-1: MzColumnPlan.solve(infinity) with fraction col in capped scroll '
      'area does not yield NaN',
      () {
        final plan = MzColumnPlan(
          const [
            MzColumn(
              id: 'f',
              title: 'Frac',
              pin: MzColumnPin.leadingScrollArea,
              width: MzColumnWidth.fraction(0.5),
            ),
            MzColumn(id: 'b', title: 'Body', width: MzColumnWidth.fixed(100)),
          ],
          pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(200)),
        );
        final sol = plan.solve(double.infinity);
        expect(sol.leadingPinnedWidth.isNaN, isFalse);
        expect(sol.trailingPinnedWidth.isNaN, isFalse);
      },
    );
  });

  group('Blind QA Round 5 regressions', () {
    testWidgets(
      'P0-1: removing or hiding widget-cell / footer column does not invoke '
      'removed/hidden builder',
      (tester) async {
        var cols = ['a', 'b'];
        var hideB = false;
        final totals = {'a': 10, 'b': 20};
        final builtHidden = <Object>[];
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    columns: [
                      for (final id in cols)
                        MzColumn(
                          id: id,
                          title: id,
                          hidden: id == 'b' && hideB,
                          width: const MzColumnWidth.fixed(100),
                          cellBuilder: (context, cell) {
                            if (id == 'b' && hideB) builtHidden.add(id);
                            return Text('$id-${cell.row}');
                          },
                        ),
                    ],
                    footer: MzTableFooter(
                      cellBuilder: (context, col) =>
                          Text('Sum=${totals[col.id]!}'),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        rebuild(() => hideB = true);
        await tester.pumpAndSettle();
        expect(builtHidden, isEmpty);

        rebuild(() {
          cols = ['a'];
          totals.remove('b');
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Sum=10'), findsOneWidget);
      },
    );

    testWidgets(
      'P0-2: MzCellRange.clampTo clamps negative rows and clipboard copy does '
      'not throw RangeError',
      (tester) async {
        expect(
          const MzCellRange(-2, 'a', 2, 'b').clampTo(5),
          const MzCellRange(0, 'a', 2, 'b'),
        );
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final rows = ['r0', 'r1', 'r2', 'r3', 'r4'];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable.builder(
                controller: controller,
                rowCount: rows.length,
                rowKey: (i) => rows[i],
                navigation: const MzTableNavigation.cells(),
                selection: const MzTableSelection.cells(),
                clipboard: const MzTableClipboard(),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => rows[i],
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tapAt(
          tester.getTopLeft(find.byType(MzTable)) + const Offset(50, 72),
        );
        await tester.pumpAndSettle();
        controller.range.setRange(const MzCellRange(-2, 'a', 2, 'a'));
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'P0-3: MzTableGroupPanel deduplicates duplicate groupedColumns IDs',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTableGroupPanel(
                columns: const [MzColumn(id: 'a', title: 'Alpha')],
                grouping: MzTableGrouping(
                  groupedColumns: const ['a', 'a'],
                  onGroupingChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Alpha'), findsOneWidget);
      },
    );

    testWidgets(
      'P1-1: cellRectOf returns null when scrolled under pin and prevents '
      'phantom fill handle',
      (tester) async {
        final hScroll = ScrollController();
        final controller = MzTableController();
        addTearDown(() {
          hScroll.dispose();
          controller.dispose();
        });
        final fills = <Object>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 300,
                child: MzTable.builder(
                  controller: controller,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: hScroll,
                  ),
                  header: const MzTableHeader(height: 48),
                  itemExtent: 48,
                  rowCount: 5,
                  rowKey: (i) => i,
                  navigation: const MzTableNavigation.cells(),
                  selection: const MzTableSelection.cells(),
                  editing: MzTableEditing(onEdit: (_) {}, onFill: fills.add),
                  columns: [
                    MzColumn(
                      id: 'pin',
                      title: 'Pin',
                      pin: MzColumnPin.leading,
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'P$i',
                    ),
                    for (var c = 0; c < 10; c++)
                      MzColumn(
                        id: 'c$c',
                        title: 'C$c',
                        width: const MzColumnWidth.fixed(100),
                        text: (i) => 'v$i-$c',
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        controller.range.setRange(const MzCellRange.cell(0, 'c0'));
        await tester.pumpAndSettle();
        hScroll.jumpTo(150);
        await tester.pumpAndSettle();

        final row0 = tester
            .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
            .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
        expect(row0.cellRectOf('c0'), isNull);

        final origin = tester.getTopLeft(find.byType(MzTable));
        final drag = await tester.startGesture(
          origin + const Offset(98, 94),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(0, 100));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        expect(fills, isEmpty);
      },
    );

    test(
      'P1-2: MzColumnPlan.solve(infinity/NaN) with pinned flex avoids NaN',
      () {
        final plan = MzColumnPlan(const [
          MzColumn(
            id: 'p1',
            title: 'P1',
            pin: MzColumnPin.leading,
            width: MzColumnWidth.flex(),
          ),
          MzColumn(id: 'b1', title: 'B1', width: MzColumnWidth.fraction(0.5)),
        ]);
        for (final w in [double.infinity, double.nan, -100.0]) {
          final s = plan.solve(w);
          expect(s.bodyContentWidth.isNaN, isFalse);
          expect(s.leadingPinnedWidth.isNaN, isFalse);
          expect(s.widthById['p1']!.isFinite, isTrue);
          expect(s.widthById['b1']!.isFinite, isTrue);
        }
      },
    );
  });

  group('Blind QA Round 6 regressions', () {
    testWidgets(
      'P0-1: empty table with emptyHasScrollBody: true and footer in short '
      'viewport does not overflow',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 60,
                child: MzTable.builder(
                  rowCount: 0,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(150),
                      text: (_) => '',
                    ),
                  ],
                  emptyBuilder: (_) => const Center(child: Text('Empty')),
                  emptyHasScrollBody: true,
                  footer: MzTableFooter(cellBuilder: (_, _) => const Text('T')),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'P0-2: theme lerp methods clamp negative overshoot (t < 0 / t > 1)',
      () {
        const themeA = MzTableThemeData(
          dataRowHeight: 10,
          selectionCheckbox: MzCheckboxStyle(radius: 0, borderWidth: 0),
          pinTheme: MzTablePinThemeData(shadow: MzPinShadow.none),
          scrollbars: MzTableScrollbars(gutterExtent: 0, thickness: 2),
        );
        const themeB = MzTableThemeData(
          dataRowHeight: 60,
          selectionCheckbox: MzCheckboxStyle(
            size: 24,
            radius: 8,
            borderWidth: 3,
          ),
          pinTheme: MzTablePinThemeData(
            shadow: MzPinShadow(width: 12, appearDistance: 20),
          ),
          scrollbars: MzTableScrollbars(gutterExtent: 16, thickness: 12),
        );
        for (final t in [-0.25, -0.15, 1.25]) {
          final lerped = themeA.lerp(themeB, t);
          expect(lerped.dataRowHeight, greaterThanOrEqualTo(0));
          expect(lerped.selectionCheckbox!.size, greaterThan(0));
          expect(lerped.selectionCheckbox!.radius, greaterThanOrEqualTo(0));
          expect(
            lerped.selectionCheckbox!.borderWidth,
            greaterThanOrEqualTo(0),
          );
          expect(lerped.pinTheme.shadow!.width, greaterThanOrEqualTo(0));
          expect(lerped.pinTheme.shadow!.appearDistance, greaterThan(0));
          expect(lerped.scrollbars!.gutterExtent, greaterThanOrEqualTo(0));
          expect(lerped.scrollbars!.thickness, greaterThanOrEqualTo(0));
        }
      },
    );

    testWidgets(
      'P1-1: fill handle does not hit-test or show precise cursor at clipped '
      'cell edge behind trailing pinned column',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final fills = <MzCellFill>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 300,
                child: MzTable.builder(
                  controller: controller,
                  header: const MzTableHeader(height: 44),
                  itemExtent: 40,
                  rowCount: 6,
                  rowKey: (i) => i,
                  navigation: const MzTableNavigation.cells(),
                  selection: const MzTableSelection.cells(),
                  editing: MzTableEditing(onEdit: (_) {}, onFill: fills.add),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'a$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'b$i',
                    ),
                    MzColumn(
                      id: 'pin',
                      title: 'Pin',
                      pin: MzColumnPin.trailing,
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'p$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        controller.range.setRange(const MzCellRange(0, 'b', 0, 'b'));
        await tester.pump();

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(198, 82));
        await tester.pump();
        final cursor = RendererBinding.instance.mouseTracker
            .debugDeviceActiveCursor(1);
        await mouse.removePointer();
        expect(cursor, isNot(SystemMouseCursors.precise));

        final drag = await tester.startGesture(
          const Offset(198, 82),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveTo(const Offset(198, 200));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        expect(fills, isEmpty);
      },
    );

    testWidgets(
      'P1-2: MzBandLayout.spanned handles taps and secondary taps on upper '
      'half of grown leaf header cells',
      (tester) async {
        final sorts = <Object>[];
        final secondary = <Object>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTableTheme(
                  data: const MzTableThemeData(
                    bandTheme: MzTableRowThemeData(height: 40),
                    headerCellTheme: MzTableHeaderCellThemeData(
                      bandLayout: MzBandLayout.spanned,
                    ),
                  ),
                  child: MzTable.builder(
                    rowCount: 3,
                    columns: [
                      MzColumn(
                        id: 'id',
                        title: 'ID',
                        width: const MzColumnWidth.fixed(100),
                        text: (i) => '$i',
                      ),
                      MzColumnGroup(
                        id: 'g1',
                        label: 'Group',
                        children: [
                          MzColumn(
                            id: 'a',
                            title: 'A',
                            width: const MzColumnWidth.fixed(100),
                            text: (i) => 'a$i',
                          ),
                          MzColumn(
                            id: 'b',
                            title: 'B',
                            width: const MzColumnWidth.fixed(100),
                            text: (i) => 'b$i',
                          ),
                        ],
                      ),
                    ],
                    header: MzTableHeader(
                      height: 40,
                      onColumnSecondaryTap: (col, _) => secondary.add(col.id),
                    ),
                    sorting: MzTableSorting(
                      sortKeys: const [],
                      onSort: (change) => sorts.add(change.columnId),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(50, 20));
        await tester.pumpAndSettle();
        await tester.tapAt(
          const Offset(50, 20),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        // Tap on the group band above column 'a' must still NOT sort 'a'.
        await tester.tapAt(const Offset(150, 20));
        await tester.pumpAndSettle();

        expect(sorts, ['id']);
        expect(secondary, ['id']);
      },
    );

    testWidgets(
      'P1-3: combined row + column selection selects column on header tap',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  controller: controller,
                  rowCount: 5,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'a$i',
                    ),
                  ],
                  selection: const MzTableSelection.rows(
                    selected: MzSelectedRows.none,
                    cells: MzTableSelection.columns(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Header 'a' sits after the checkbox column (44px wide).
        await tester.tapAt(const Offset(90, 20));
        await tester.pumpAndSettle();
        expect(controller.range.columns, contains('a'));
      },
    );

    testWidgets(
      'P1-4: combined row + cell-range selection with MzRowReordering uses '
      'handle pickup on desktop instead of hijacking cell drags',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final reorders = <MzRowReorderEvent>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  controller: controller,
                  rowCount: 10,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'a$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'b$i',
                    ),
                  ],
                  navigation: const MzTableNavigation.cells(),
                  selection: const MzTableSelection.rows(
                    selected: MzSelectedRows.none,
                    cells: MzTableSelection.cells(),
                  ),
                  rowReordering: MzRowReordering(onReorder: reorders.add),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final drag = await tester.startGesture(
          const Offset(140, 60),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveTo(const Offset(260, 140));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();

        expect(reorders, isEmpty);
        expect(controller.range.ranges, isNotEmpty);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      'P1-5: clipboard copy works when a column or individual cell is selected',
      (tester) async {
        String? copiedText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text'] as String?;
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

        final controller = MzTableController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  controller: controller,
                  rowCount: 3,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'a$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'b$i',
                    ),
                  ],
                  selection: const MzTableSelection.columns(),
                  clipboard: const MzTableClipboard(),
                  contextMenuBuilder: (_, details) =>
                      MzTableMaterialContextMenu(details: details),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Tap header 'a' to select column 'a' (cursor stays null).
        await tester.tapAt(const Offset(75, 20));
        await tester.pumpAndSettle();
        expect(controller.range.columns, {'a'});

        await tester.tapAt(
          const Offset(75, 60),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy'));
        await tester.pumpAndSettle();
        expect(copiedText, 'a0\na1\na2');

        // Individual cell selection also copies cleanly.
        copiedText = null;
        controller.range
          ..clear()
          ..selectCell(1, 'b');
        await tester.pumpAndSettle();
        await tester.tapAt(
          const Offset(200, 100),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy'));
        await tester.pumpAndSettle();
        expect(copiedText, 'b1');
      },
    );

    testWidgets(
      'P1-6: MzCellChoiceEditor flips its dropdown on-screen when editing a '
      'bottom row',
      (tester) async {
        tester.view.physicalSize = const Size(400, 220);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable.builder(
                header: const MzTableHeader(height: 44),
                itemExtent: 44,
                rowCount: 4,
                rowKey: (i) => i,
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(onEdit: (_) {}),
                columns: [
                  MzColumn(
                    id: 'status',
                    title: 'Status',
                    width: const MzColumnWidth.fixed(160),
                    type: MzColumnType.choice<String>(
                      value: (_) => 'Open',
                      options: const ['Open', 'Closed', 'Pending'],
                      editable: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(80, 198));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();

        final pendingRect = tester.getRect(find.text('Pending'));
        expect(pendingRect.top, greaterThanOrEqualTo(0));
        expect(pendingRect.bottom, lessThanOrEqualTo(220));
      },
    );
  });

  group('Blind QA Round 7 regressions', () {
    testWidgets('P0-1: toRangeEnd ignores negative range.focusRow', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final items = ['r0', 'r1', 'r2'];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: MzTable.builder(
                controller: controller,
                autofocus: true,
                rowCount: items.length,
                rowKey: (i) => items[i],
                itemExtent: 40,
                navigation: const MzTableNavigation.cells(),
                selection: const MzTableSelection.cells(),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => items[i],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      controller.range.setRange(const MzCellRange(-1, 'a', -1, 'a'));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'P0-2: MzScrollbarStyle.lerp clamps negative overshoot and preserves '
      't=0/t=1 identity',
      (tester) async {
        const sbA = MzTableScrollbars();
        const sbB = MzTableScrollbars(thickness: 12, gutterExtent: 20);
        expect(MzTableScrollbars.lerp(sbA, sbB, 0), sbA);
        expect(MzTableScrollbars.lerp(sbA, sbB, 1), sbB);
        expect(
          MzScrollbarStyle.lerp(
            null,
            const MzScrollbarStyle(minThumbLength: 30),
            0,
          ),
          isNull,
        );

        const a = MzTableThemeData(
          scrollbars: MzTableScrollbars(
            style: MzScrollbarStyle(minThumbLength: 20, crossAxisMargin: 2),
          ),
        );
        const b = MzTableThemeData(
          scrollbars: MzTableScrollbars(
            style: MzScrollbarStyle(minThumbLength: 50, crossAxisMargin: 10),
          ),
        );
        final overshot = a.lerp(b, -2);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTableTheme(
                data: overshot,
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: MzTable.builder(
                    rowCount: 10,
                    rowKey: (i) => 'r$i',
                    itemExtent: 40,
                    columns: [
                      MzColumn(
                        id: 'a',
                        title: 'A',
                        width: const MzColumnWidth.fixed(300),
                        text: (i) => 'a$i',
                      ),
                      MzColumn(
                        id: 'b',
                        title: 'B',
                        width: const MzColumnWidth.fixed(300),
                        text: (i) => 'b$i',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P0-3: MzSwipeActionThemeData.lerp clamps negative actionWidth on '
      'overshoot',
      (tester) async {
        const a = MzTableThemeData(
          swipeActionTheme: MzSwipeActionThemeData(actionWidth: 60),
        );
        const b = MzTableThemeData(
          swipeActionTheme: MzSwipeActionThemeData(actionWidth: 100),
        );
        final overshot = a.lerp(b, -2);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTableTheme(
                data: overshot,
                child: SizedBox(
                  width: 400,
                  height: 300,
                  child: MzTable.builder(
                    rowCount: 3,
                    rowKey: (i) => 'r$i',
                    itemExtent: 40,
                    columns: [
                      MzColumn(
                        id: 'a',
                        title: 'A',
                        width: const MzColumnWidth.fixed(200),
                        text: (i) => 'a$i',
                      ),
                    ],
                    rowSwiping: MzRowSwiping(
                      start: [MzSwipeAction(label: 'Del', onPressed: (_) {})],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.dragFrom(const Offset(100, 60), const Offset(80, 0));
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P1-1: pointer events inside expanded MzRowDetails do not trigger '
      'parent row tap, context menu, or reorder drag',
      (tester) async {
        final rowTaps = <int>[];
        final menuCalls = <int>[];
        final reorderEvents = <MzRowReorderEvent>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 500,
                height: 400,
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => 'r$i',
                  itemExtent: 40,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(200),
                      text: (i) => 'a$i',
                    ),
                  ],
                  gestures: MzTableGestures(
                    onRowTap: (d) {
                      rowTaps.add(d.index);
                      return .forwarded;
                    },
                  ),
                  contextMenuBuilder: (_, d) {
                    menuCalls.add(d.index);
                    return const Text('MENU');
                  },
                  rowReordering: MzRowReordering(
                    pickup: MzRowPickup.drag,
                    onReorder: reorderEvents.add,
                  ),
                  rowDetails: MzRowDetails(
                    expanded: const {'r0'},
                    onExpansionChanged: (_) {},
                    builder: (_, _) => const SizedBox(
                      key: ValueKey('detail-area'),
                      height: 100,
                      child: ColoredBox(color: Colors.amber),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('detail-area')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('detail-area')),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        final drag = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('detail-area'))),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(0, 80));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();

        expect(rowTaps, isEmpty);
        expect(menuCalls, isEmpty);
        expect(reorderEvents, isEmpty);
      },
    );

    testWidgets(
      'P1-2: tapHeader uses cellSelection.mode on combined row+column '
      'selection',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  controller: controller,
                  rowCount: 3,
                  rowKey: (i) => 'r$i',
                  itemExtent: 40,
                  selection: const MzTableSelection.rows(
                    selected: MzSelectedRows.none,
                    mode: MzSelectionMode.none,
                    cells: MzTableSelection.columns(),
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'a$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'b$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.tapAt(const Offset(50, 20));
        await tester.pumpAndSettle();
        expect(controller.range.columns, equals({'a'}));
      },
    );

    test(
      'P1-3: plain pinned flex column uses free width after capped scroll area',
      () {
        final plan = MzColumnPlan(
          const [
            MzColumn(
              id: 'pinFlex',
              width: MzColumnWidth.flex(minExtent: 20),
              pin: MzColumnPin.leading,
            ),
            MzColumn(
              id: 'area1',
              width: MzColumnWidth.fixed(300),
              pin: MzColumnPin.leadingScrollArea,
            ),
            MzColumn(
              id: 'area2',
              width: MzColumnWidth.fixed(200),
              pin: MzColumnPin.leadingScrollArea,
            ),
            MzColumn(id: 'body', width: MzColumnWidth.fixed(150)),
          ],
          pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(100)),
        );
        final sol = plan.solve(400);
        expect(sol.leadingScrollAreaWidth, 100);
        expect(sol.widthById['pinFlex'], 150);
      },
    );

    test('P2-1: MzColumnFilterDetails.inputOf preserves filter when checked '
        'holds stale values', () {
      const col = MzColumn(id: 'city', title: 'City');
      final details = MzColumnFilterDetails(
        column: col,
        title: 'Filter City',
        query: '',
        values: const ['NYC', 'LA'],
        checked: const {'NYC', 'STALE_CITY'},
        format: MzColumn.defaultFormat,
        onChanged: (_) {},
      );
      final input = details.inputOf('', const {'NYC', 'STALE_CITY'});
      expect(input.values, isNotNull);
    });
  });

  group('Blind QA Round 8 regressions', () {
    testWidgets(
      'P0-1: _toggleRow does not crash when selection.onChanged clears cursor',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var selected = MzSelectedRows.none;
        var clearNext = false;
        late StateSetter setOuter;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setOuter = setState;
                  return MzTable.builder(
                    controller: ctrl,
                    rowCount: 3,
                    rowKey: (r) => 'r$r',
                    navigation: const MzTableNavigation.rows(),
                    selection: MzTableSelection.rows(
                      selected: selected,
                      onChanged: (change) {
                        if (clearNext) ctrl.cursor.value = null;
                        setOuter(() => selected = change.applyTo(selected));
                      },
                    ),
                    columns: [
                      MzColumn(id: 'a', title: 'A', text: (r) => 'A$r'),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.byType(MzTable));
        await tester.tapAt(topLeft + const Offset(50, 72));
        await tester.pumpAndSettle();

        clearNext = true;
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P0-2: overshooting contextMenuAnimationStyle curves do not crash '
      'MzTableMenuAnchor or MzMaterialMenuPanel',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzMaterialTableTheme(
                child: MzTable.builder(
                  rowCount: 3,
                  columns: [MzColumn(id: 'a', title: 'A', text: (r) => 'A$r')],
                  contextMenuAnimationStyle: const AnimationStyle(
                    curve: Curves.easeOutBack,
                    reverseCurve: Curves.easeInBack,
                    duration: Duration(milliseconds: 300),
                  ),
                  contextMenuBuilder: (context, details) =>
                      MzTableMaterialContextMenu.popup(
                        details: details,
                        sections: [
                          [
                            ContextMenuButtonItem(
                              label: 'Act',
                              onPressed: () {},
                            ),
                          ],
                        ],
                      ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.byType(MzTable));
        await tester.tapAt(
          topLeft + const Offset(50, 72),
          buttons: kSecondaryMouseButton,
        );
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        await tester.pumpAndSettle();
        // Close with overshooting reverseCurve too.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P0-3: MzPinExtent.fraction(0) at infinity and NaN resolveWith do not '
      'propagate NaN into layout',
      (tester) async {
        final plan = MzColumnPlan(
          const [
            MzColumn(
              id: 'a',
              title: 'A',
              pin: MzColumnPin.leadingScrollArea,
              width: MzColumnWidth.fixed(100),
            ),
            MzColumn(id: 'b', title: 'B', width: MzColumnWidth.fixed(100)),
          ],
          pinning: const MzTablePinning(leadingExtent: MzPinExtent.fraction(0)),
        );
        final sol = plan.solve(double.infinity);
        expect(sol.leadingScrollAreaWidth.isFinite, isTrue);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable.builder(
                rowCount: 3,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    pin: MzColumnPin.leadingScrollArea,
                    width: const MzColumnWidth.fixed(100),
                    text: (r) => 'A$r',
                  ),
                  MzColumn(
                    id: 'b',
                    title: 'B',
                    width: const MzColumnWidth.fixed(100),
                    text: (r) => 'B$r',
                  ),
                ],
                pinning: MzTablePinning(
                  leadingExtent: MzPinExtent.resolveWith((_) => double.nan),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P1-1: MzRowSwiping clamps offset back to 0 when open side actions '
      'become empty',
      (tester) async {
        var swiping = MzRowSwiping(
          end: [MzSwipeAction(label: 'Delete', onPressed: (_) {})],
        );
        late StateSetter setOuter;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setOuter = setState;
                  return MzTable.builder(
                    rowCount: 3,
                    rowKey: (r) => 'r$r',
                    rowSwiping: swiping,
                    columns: [
                      MzColumn(
                        id: 'a',
                        title: 'A',
                        width: const MzColumnWidth.flex(),
                        cellBuilder: (ctx, cell) => Text('Cell ${cell.row}'),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final beforeLeft = tester.getTopLeft(find.text('Cell 0')).dx;
        final topLeft = tester.getTopLeft(find.byType(MzTable));
        final gesture = await tester.startGesture(
          topLeft + const Offset(300, 72),
        );
        for (var i = 0; i < 6; i++) {
          await gesture.moveBy(const Offset(-25, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        setOuter(() => swiping = const MzRowSwiping());
        await tester.pumpAndSettle();

        expect(
          tester.getTopLeft(find.text('Cell 0')).dx,
          closeTo(beforeLeft, 1),
        );
      },
    );

    testWidgets(
      'P1-2: cutCells skips onCut when all copied rows vanish mid-await',
      (tester) async {
        final completer = Completer<void>();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              await completer.future;
              return null;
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

        var rowCount = 3;
        final cuts = <MzCellCut>[];
        late StateSetter setOuter;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setOuter = setState;
                  return MzTable.builder(
                    rowCount: rowCount,
                    rowKey: (r) => 'r$r',
                    navigation: const MzTableNavigation.cells(),
                    selection: const MzTableSelection.cells(),
                    clipboard: MzTableClipboard(onCut: cuts.add),
                    columns: [
                      MzColumn(id: 'a', title: 'A', text: (r) => 'A$r'),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.byType(MzTable));
        await tester.tapAt(topLeft + const Offset(40, 48 + 48 * 2 + 24));
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();

        setOuter(() => rowCount = 1);
        await tester.pump();

        completer.complete();
        await tester.pumpAndSettle();

        expect(cuts, isEmpty);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    test(
      'P1-3: MzColumnWidth asserts finite fixed/resizable/fit/minExtent',
      () {
        expect(
          () => MzColumnWidth.fixed(double.infinity),
          throwsAssertionError,
        );
        expect(
          () => MzColumnWidth.resizable(double.infinity),
          throwsAssertionError,
        );
        expect(
          () => MzColumnWidth.fit(initial: double.infinity),
          throwsAssertionError,
        );
        expect(
          () => MzColumnWidth.flex(minExtent: double.infinity),
          throwsAssertionError,
        );
      },
    );
  });

  group('Blind QA Round 9 regressions', () {
    testWidgets(
      'P0-1: pasteCells does not throw RangeError when onRangeChanged '
      'shrinks rows',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        var rowCount = 5;
        final pastes = <MzCellPaste>[];
        late StateSetter setOuter;

        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.getData') {
              return <String, dynamic>{'text': 'hello\tworld'};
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

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: StatefulBuilder(
              builder: (context, setState) {
                setOuter = setState;
                return SizedBox(
                  width: 400,
                  height: 300,
                  child: MzTable.builder(
                    controller: controller,
                    autofocus: true,
                    rowCount: rowCount,
                    rowKey: (row) {
                      if (row >= rowCount) {
                        throw RangeError.index(row, List.filled(rowCount, 0));
                      }
                      return 'k$row';
                    },
                    columns: [
                      MzColumn(
                        id: 'a',
                        title: 'A',
                        width: const MzColumnWidth.fixed(150),
                        text: (r) => 'a$r',
                      ),
                      MzColumn(
                        id: 'b',
                        title: 'B',
                        width: const MzColumnWidth.fixed(150),
                        text: (r) => 'b$r',
                      ),
                    ],
                    navigation: const MzTableNavigation.cells(),
                    selection: MzTableSelection.cells(
                      onRangeChanged: (_) => setOuter(() => rowCount = 0),
                    ),
                    clipboard: MzTableClipboard(onPaste: pastes.add),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        controller.cursor.value = const MzCellPosition(row: 2, column: 'a');
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(pastes, hasLength(1));
        expect(pastes.single.row, 2);
        expect(pastes.single.rowKey, 'k2');
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'P1-2: nested MzTable inside MzRowDetails does not hijack outer '
      'context-menu anchor, tooltip anchor, or range drag',
      (tester) async {
        final outerCtrl = MzTableController();
        addTearDown(outerCtrl.dispose);
        final innerCtrl = MzTableController();
        addTearDown(innerCtrl.dispose);
        final menuAnchors = <Offset>[];
        final rangeChanges = <MzCellRangeChange>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 500,
                child: MzTable.builder(
                  controller: outerCtrl,
                  autofocus: true,
                  rowCount: 3,
                  rowKey: (r) => 'outer-$r',
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(200),
                      text: (r) => 'Outer $r',
                      tooltip: (r) => 'Outer tip $r',
                    ),
                  ],
                  navigation: const MzTableNavigation.cells(),
                  selection: MzTableSelection.cells(
                    onRangeChanged: rangeChanges.add,
                  ),
                  tooltips: const MzCellTooltips(waitDuration: Duration.zero),
                  contextMenuBuilder: (_, d) {
                    menuAnchors.add(d.anchor);
                    return const SizedBox.shrink();
                  },
                  rowDetails: MzRowDetails(
                    expanded: const {'outer-0'},
                    builder: (_, _) => SizedBox(
                      height: 200,
                      child: MzTable.builder(
                        controller: innerCtrl,
                        rowCount: 5,
                        rowKey: (r) => 'inner-$r',
                        columns: [
                          MzColumn(
                            id: 'a',
                            title: 'Inner',
                            width: const MzColumnWidth.fixed(120),
                            text: (r) => 'Inner $r',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 2A: Context menu anchor for outer row 1 must be below detail (>240).
        outerCtrl.cursor.value = const MzCellPosition(row: 1, column: 'a');
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f10);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        expect(menuAnchors, hasLength(1));
        expect(menuAnchors.single.dy, greaterThan(240));

        // 2B: Range drag from outer row 0 into the nested table area must NOT
        // jump to nested row index 2.
        rangeChanges.clear();
        final g = await tester.startGesture(
          const Offset(100, 72),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await g.moveTo(const Offset(100, 200));
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();
        expect(rangeChanges, isNotEmpty);
        expect(rangeChanges.last.ranges.last.focusRow, 0);
      },
    );

    testWidgets(
      'P1-3: stuck scrolled-past column blocks grabbing occluded fill handle '
      'of covered body cell',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final hScroll = ScrollController();
        addTearDown(hScroll.dispose);
        final fills = <MzCellFill>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 300,
                child: MzTable.builder(
                  controller: ctrl,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: hScroll,
                  ),
                  rowCount: 5,
                  rowKey: (r) => 'r$r',
                  columns: [
                    MzColumn(
                      id: 'sticky',
                      title: 'S',
                      width: const MzColumnWidth.fixed(100),
                      pin: MzColumnPin.leadingWhenScrolledPast,
                      text: (r) => 'S$r',
                    ),
                    MzColumn(
                      id: 'c1',
                      title: 'C1',
                      width: const MzColumnWidth.fixed(100),
                      text: (r) => 'C1-$r',
                    ),
                    MzColumn(
                      id: 'c2',
                      title: 'C2',
                      width: const MzColumnWidth.fixed(200),
                      text: (r) => 'C2-$r',
                    ),
                    MzColumn(
                      id: 'c3',
                      title: 'C3',
                      width: const MzColumnWidth.fixed(200),
                      text: (r) => 'C3-$r',
                    ),
                  ],
                  navigation: const MzTableNavigation.cells(),
                  selection: const MzTableSelection.cells(),
                  editing: MzTableEditing(onFill: fills.add),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        ctrl.cursor.value = const MzCellPosition(row: 0, column: 'c1');
        ctrl.range.setRange(const MzCellRange(0, 'c1', 0, 'c1'));
        await tester.pump();

        // Scroll horizontally by 120 so c1's right edge (x = 80) is behind
        // stuck 'sticky' (x = 0..100).
        hScroll.jumpTo(120);
        await tester.pumpAndSettle();

        final g = await tester.startGesture(
          const Offset(80, 94),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await g.moveTo(const Offset(80, 220));
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();

        expect(fills, isEmpty);
      },
    );

    testWidgets(
      'P1-4: MzCellDateEditor updates displayed value on second date pick in '
      'MzEditMode.row',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var pickCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTableSlots(
                showDatePicker: (_, _) async => ++pickCount == 1
                    ? DateTime(2026, 7, 20)
                    : DateTime(2027, 8, 21),
                child: SizedBox(
                  width: 400,
                  height: 300,
                  child: MzTable.builder(
                    controller: ctrl,
                    autofocus: true,
                    rowCount: 2,
                    rowKey: (r) => 'r$r',
                    columns: [
                      MzColumn(
                        id: 'd',
                        title: 'Date',
                        width: const MzColumnWidth.fixed(180),
                        type: MzColumnType.date(
                          value: (r) => DateTime(2025, 1, r + 1),
                          editable: true,
                        ),
                      ),
                      MzColumn(
                        id: 'n',
                        title: 'Note',
                        width: const MzColumnWidth.fixed(180),
                        text: (r) => 'N$r',
                        editor: (_, cell, draft) =>
                            MzCellTextEditor(cell: cell, draft: draft),
                      ),
                    ],
                    navigation: const MzTableNavigation.cells(),
                    editing: MzTableEditing(
                      mode: MzEditMode.row,
                      onEdit: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        ctrl.cursor.value = const MzCellPosition(row: 0, column: 'd');
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.text('2026-07-20'), findsOneWidget);

        await tester.tap(find.byType(MzCellDateEditor));
        await tester.pumpAndSettle();
        expect(find.text('2027-08-21'), findsOneWidget);
      },
    );

    testWidgets('P1-5: MzTablePager does not overflow at narrow widths', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 180,
                child: MzTablePager(
                  page: 0,
                  pageSize: 10,
                  totalRows: 50,
                  onPageChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'P2-6: MzCellBar does not paint negative-width rect on tiny columns',
      (tester) async {
        final marks = _StaticBarMarks(const {
          'tiny',
        }, const MzCellBar(0.5, Colors.blue));
        addTearDown(marks.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 200,
                height: 200,
                child: MzTable.builder(
                  rowCount: 1,
                  rowKey: (r) => 'r$r',
                  cellMarks: marks,
                  columns: const [
                    MzColumn(
                      id: 'tiny',
                      title: 'T',
                      width: MzColumnWidth.fixed(2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final row = tester.renderObject<RenderMzTableRow>(
          find.byType(RawMzTableRow).last,
        );
        expect(row, isNot(paints..rect(color: Colors.blue)));
      },
    );

    testWidgets(
      'P2-7: mzMaterialEditorDecoration resolves BorderRadiusDirectional '
      'using ambient TextDirection in RTL',
      (tester) async {
        late InputDecoration resolved;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.rtl,
            child: Builder(
              builder: (context) {
                resolved = mzMaterialEditorDecoration(
                  context,
                  MzCellEditorKind.text,
                  const MzCellEditorStyle(
                    border: RoundedRectangleBorder(
                      borderRadius: BorderRadiusDirectional.only(
                        topStart: Radius.circular(12),
                      ),
                    ),
                  ),
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        final outline = resolved.border! as OutlineInputBorder;
        expect(outline.borderRadius.topRight, const Radius.circular(12));
        expect(outline.borderRadius.topLeft, Radius.zero);
      },
    );

    test('P2-8: MzTableThemeData.lerp clamps elevation >= 0 on overshoot', () {
      const a = MzTableThemeData(elevation: 2);
      const b = MzTableThemeData(elevation: 8);
      final under = a.lerp(b, -0.5);
      expect(under.elevation, greaterThanOrEqualTo(0));
    });
  });

  group('Blind QA Round 10 regressions', () {
    testWidgets(
      'P1-1: MzCellChoiceEditor<String> picked values bypass string re-parsing',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final ends = <MzCellEditEnd>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 200,
                child: MzTable.builder(
                  controller: ctrl,
                  rowCount: 2,
                  rowKey: (i) => 'r$i',
                  navigation: const MzTableNavigation.cells(),
                  editing: MzTableEditing(
                    onEdit: (e) {
                      if (e is MzCellEditEnd) ends.add(e);
                    },
                  ),
                  columns: [
                    MzColumn(
                      id: 'emptyOpt',
                      title: 'EmptyOpt',
                      type: MzColumnType.choice<String>(
                        value: (_) => 'x',
                        options: const ['', 'x'],
                        labelOf: (v) => v.isEmpty ? '(Empty)' : v,
                        editable: true,
                      ),
                    ),
                    MzColumn(
                      id: 'swapOpt',
                      title: 'SwapOpt',
                      type: MzColumnType.choice<String>(
                        value: (_) => 'A',
                        options: const ['A', 'B'],
                        labelOf: (v) => v == 'A' ? 'B' : 'A',
                        editable: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 'r0',
          column: 'emptyOpt',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('(Empty)'));
        await tester.pumpAndSettle();
        expect(ends.last.value, '');

        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 'r0',
          column: 'swapOpt',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('A').last);
        await tester.pumpAndSettle();
        expect(ends.last.value, 'B');
      },
    );

    testWidgets(
      'P1-2: header resize handles disappear when non-pinned header scrolls '
      'off and track SliverAppBar overlap',
      (tester) async {
        // Case 1: non-pinned header scrolled off-screen.
        final vScroll = ScrollController();
        addTearDown(vScroll.dispose);
        final events1 = <MzColumnResizeEvent>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 30,
                  rowKey: (i) => 'r$i',
                  verticalDetails: ScrollableDetails.vertical(
                    controller: vScroll,
                  ),
                  header: const MzTableHeader(pinned: false),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.resizable(120),
                      text: (i) => 'A$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.resizable(120),
                      text: (i) => 'B$i',
                    ),
                  ],
                  columnResizing: MzColumnResizing(
                    vicinity: MzResizeVicinity.header,
                    onResize: events1.add,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        vScroll.jumpTo(300);
        await tester.pumpAndSettle();

        final g1 = await tester.startGesture(
          const Offset(118, 20),
          kind: PointerDeviceKind.mouse,
        );
        await g1.moveBy(const Offset(30, 0));
        await g1.up();
        await tester.pumpAndSettle();
        expect(events1, isEmpty);

        // Case 2: pinned SliverAppBar overlap shifts visible pinned header.
        final sliverScroll = ScrollController();
        addTearDown(sliverScroll.dispose);
        final events2 = <MzColumnResizeEvent>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: CustomScrollView(
                  controller: sliverScroll,
                  slivers: [
                    const SliverAppBar(
                      pinned: true,
                      toolbarHeight: 60,
                      expandedHeight: 60,
                    ),
                    MzSliverTable.builder(
                      rowCount: 30,
                      rowKey: (i) => 'r$i',
                      header: const MzTableHeader(height: 40),
                      columns: [
                        MzColumn(
                          id: 'a',
                          title: 'A',
                          width: const MzColumnWidth.resizable(100),
                          text: (i) => 'A$i',
                        ),
                        MzColumn(
                          id: 'b',
                          title: 'B',
                          width: const MzColumnWidth.resizable(100),
                          text: (i) => 'B$i',
                        ),
                      ],
                      columnResizing: MzColumnResizing(
                        vicinity: MzResizeVicinity.header,
                        onResize: events2.add,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        sliverScroll.jumpTo(200);
        await tester.pumpAndSettle();

        final g2 = await tester.startGesture(
          const Offset(98, 80),
          kind: PointerDeviceKind.mouse,
        );
        await g2.moveBy(const Offset(40, 0));
        await g2.up();
        await tester.pumpAndSettle();
        expect(events2, isNotEmpty);
      },
    );

    testWidgets(
      'P1-3: disclosure hit test respects pinned clipping and cell width',
      (tester) async {
        final hScroll = ScrollController();
        addTearDown(hScroll.dispose);
        var toggled = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => 'r$i',
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: hScroll,
                  ),
                  treeAt: (_) => const MzTreeNode(
                    depth: 0,
                    hasChildren: true,
                    expanded: false,
                  ),
                  tree: MzTableTree(
                    column: 'name',
                    onExpansionChanged: (_) => toggled++,
                  ),
                  columns: [
                    MzColumn(
                      id: 'pin',
                      title: 'Pin',
                      width: const MzColumnWidth.fixed(100),
                      pin: MzColumnPin.leading,
                      text: (i) => 'P$i',
                    ),
                    MzColumn(
                      id: 'name',
                      title: 'Name',
                      width: const MzColumnWidth.fixed(200),
                      text: (i) => 'N$i',
                    ),
                    MzColumn(
                      id: 'extra',
                      title: 'Extra',
                      width: const MzColumnWidth.fixed(300),
                      text: (i) => 'E$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        hScroll.jumpTo(25);
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(85, 72));
        await tester.pumpAndSettle();
        expect(toggled, 0);

        // Narrow tree column: touch tap inside adjacent column must not toggle.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => 'r$i',
                  treeAt: (_) => const MzTreeNode(
                    depth: 0,
                    hasChildren: true,
                    expanded: false,
                  ),
                  tree: MzTableTree(
                    column: 'a',
                    onExpansionChanged: (_) => toggled++,
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(24),
                      text: (i) => 'A$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(200),
                      text: (i) => 'B$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(40, 72));
        await tester.pumpAndSettle();
        expect(toggled, 0);
      },
    );

    testWidgets(
      'P1-4: mzResizeZoneAt does not grab occluded body column handle through '
      'stuck scrolled-past column',
      (tester) async {
        final hScroll = ScrollController();
        addTearDown(hScroll.dispose);
        final events = <MzColumnResizeEvent>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: 5,
                  rowKey: (i) => 'r$i',
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: hScroll,
                  ),
                  columns: [
                    MzColumn(
                      id: 'sticky',
                      title: 'S',
                      width: const MzColumnWidth.fixed(100),
                      pin: MzColumnPin.leadingWhenScrolledPast,
                      actions: const {},
                      text: (i) => 'S$i',
                    ),
                    MzColumn(
                      id: 'hiddenResiz',
                      title: 'H',
                      width: const MzColumnWidth.resizable(100),
                      text: (i) => 'H$i',
                    ),
                    MzColumn(
                      id: 'wide',
                      title: 'W',
                      width: const MzColumnWidth.fixed(400),
                      text: (i) => 'W$i',
                    ),
                  ],
                  columnResizing: MzColumnResizing(onResize: events.add),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        hScroll.jumpTo(120);
        await tester.pumpAndSettle();

        final g = await tester.startGesture(
          const Offset(78, 20),
          kind: PointerDeviceKind.mouse,
        );
        await g.moveBy(const Offset(30, 0));
        await g.up();
        await tester.pumpAndSettle();
        expect(events, isEmpty);
      },
    );

    testWidgets(
      'P1-5: cell-range drag onto trailing pinned row selects pinned row, '
      'not occluded body row beneath it',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 240,
                child: MzTable.builder(
                  controller: ctrl,
                  rowCount: 20,
                  itemExtent: 40,
                  rowKey: (i) => 'r$i',
                  pinning: const MzTablePinning(trailingRowCount: 1),
                  navigation: const MzTableNavigation.cells(),
                  selection: const MzTableSelection.cells(),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(200),
                      text: (i) => 'Row $i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final drag = await tester.startGesture(
          const Offset(100, 68),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveTo(const Offset(100, 108));
        await tester.pump();
        await drag.moveTo(const Offset(100, 220));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();

        expect(ctrl.range.ranges.last.focusRow, 19);
      },
    );

    testWidgets(
      'P1-6: secondary-tap and long-press on exposed swipe action do not leak '
      'to row callbacks',
      (tester) async {
        final secondaryTaps = <int>[];
        final longPresses = <int>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 200,
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => 'r$i',
                  gestures: MzTableGestures(
                    onRowSecondaryTap: (d) {
                      secondaryTaps.add(d.index);
                      return .forwarded;
                    },
                    onRowLongPress: (d) {
                      longPresses.add(d.index);
                      return .forwarded;
                    },
                  ),
                  rowSwiping: MzRowSwiping(
                    end: [
                      MzSwipeAction(
                        label: 'Delete',
                        color: Colors.red,
                        onPressed: (_) {},
                      ),
                    ],
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.flex(),
                      text: (i) => 'Row $i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final swipe = await tester.startGesture(const Offset(350, 72));
        for (var i = 0; i < 6; i++) {
          await swipe.moveBy(const Offset(-25, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await swipe.up();
        await tester.pumpAndSettle();
        expect(find.text('Delete'), findsOneWidget);

        final center = tester.getCenter(find.text('Delete'));
        await tester.tapAt(center, buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.longPress(find.text('Delete'));
        await tester.pumpAndSettle();

        expect(secondaryTaps, isEmpty);
        expect(longPresses, isEmpty);
      },
    );

    testWidgets(
      'P1-7: header and filter-row ArrowDown resolve merged origins, stop on '
      'group rows, and enter filter box on empty table',
      (tester) async {
        // 7A: Merged cells from header & filter row.
        final ctrl1 = MzTableController();
        addTearDown(ctrl1.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 250,
                child: MzTable.builder(
                  controller: ctrl1,
                  autofocus: true,
                  rowCount: 2,
                  rowKey: (i) => 'r$i',
                  navigation: const MzTableNavigation.cells(),
                  filtering: MzTableFiltering(onChanged: (_) {}),
                  mergedCells: MzMergedCells(
                    columnSpan: (r, c) => r == 0 && c.id == 'a' ? 2 : 1,
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(150),
                      filterKind: MzFilterInputKind.text,
                      text: (i) => 'A$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(150),
                      filterKind: MzFilterInputKind.text,
                      text: (i) => 'B$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        ctrl1.cursor.value = const MzCellPosition(row: -1, column: 'b');
        await tester.pump();
        // Down from header enters filter box 'b'; Down again enters merged
        // origin 'a'.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(ctrl1.cursor.value?.row, 0);
        expect(ctrl1.cursor.value?.column, 'a');

        // 7B: Header ArrowDown stops on group row 0 (without filter row).
        final ctrl2 = MzTableController();
        addTearDown(ctrl2.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 250,
                child: MzTable(
                  controller: ctrl2,
                  autofocus: true,
                  delegate: MzTableBuilderDelegate(
                    rowCount: 3,
                    rowKey: (i) => 'g$i',
                    rowKindAt: (i) => i == 0
                        ? const MzTableRowKind.group(level: 0)
                        : MzTableRowKind.row,
                    groupAt: (i) => i == 0
                        ? const MzTableGroup(
                            key: 'grp0',
                            columnId: 'a',
                            value: 'Group 0',
                            depth: 0,
                            count: 2,
                            collapsed: false,
                          )
                        : null,
                  ),
                  navigation: const MzTableNavigation.cells(),
                  grouping: const MzTableGrouping(),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'A$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        ctrl2.cursor.value = const MzCellPosition(row: -1, column: 'a');
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(ctrl2.cursor.value?.row, 0);

        // 7C: Empty filtered table — ArrowDown from header returns to filter
        // box.
        final ctrl3 = MzTableController();
        addTearDown(ctrl3.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 250,
                child: MzTable.builder(
                  controller: ctrl3,
                  autofocus: true,
                  rowCount: 0,
                  navigation: const MzTableNavigation.cells(),
                  filtering: MzTableFiltering(onChanged: (_) {}),
                  columns: const [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: MzColumnWidth.fixed(150),
                      filterKind: MzFilterInputKind.text,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        ctrl3.cursor.value = const MzCellPosition(row: -1, column: 'a');
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsOneWidget);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .focusNode
              .hasPrimaryFocus,
          isTrue,
        );
      },
    );

    testWidgets(
      'P1-8: RenderMzStripLabels clips minimized body strips behind stuck '
      'scrolled-past columns',
      (tester) async {
        final hScroll = ScrollController();
        addTearDown(hScroll.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => 'r$i',
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: hScroll,
                  ),
                  columns: [
                    MzColumn(
                      id: 'spacer',
                      title: 'Spacer',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'Sp$i',
                    ),
                    MzColumn(
                      id: 'stuck',
                      title: 'Stuck',
                      width: const MzColumnWidth.fixed(120),
                      pin: MzColumnPin.leadingWhenScrolledPast,
                      text: (i) => 'St$i',
                    ),
                    MzColumn(
                      id: 'mini',
                      title: 'MiniCol',
                      minimized: true,
                      text: (i) => 'M$i',
                    ),
                    MzColumn(
                      id: 'tail1',
                      title: 'Tail1',
                      width: const MzColumnWidth.fixed(200),
                      text: (i) => 'T1-$i',
                    ),
                    MzColumn(
                      id: 'tail2',
                      title: 'Tail2',
                      width: const MzColumnWidth.fixed(200),
                      text: (i) => 'T2-$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        hScroll.jumpTo(200);
        await tester.pump();

        final stripRender = tester.renderObject<RenderMzStripLabels>(
          find.byType(MzStripLabels),
        );
        expect(stripRender.strips, isEmpty);
      },
    );
  });

  group('Blind QA Round 11 regressions', () {
    testWidgets(
      'P1-1: desktop default row pickup with cell range inserts handle column',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 4,
                  rowKey: (r) => 'r$r',
                  indexOfRowKey: (k) => int.parse((k as String).substring(1)),
                  itemExtent: 40,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(150),
                      text: (r) => 'A$r',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(150),
                      text: (r) => 'B$r',
                    ),
                  ],
                  selection: const MzTableSelection.cells(),
                  rowReordering: MzRowReordering(onReorder: (_) {}),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final plan = MzSliverTable.planOf(
          tester.element(find.byType(RawMzTableRow).first),
        );
        expect(
          plan.leaves.any((c) => c.id == MzRowReordering.handleColumnId),
          isTrue,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      'P1-2: multi-row dragItems including a leading pinned row preserves drop',
      (tester) async {
        final ends = <MzRowReorderEnd>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 6,
                  rowKey: (r) => 'r$r',
                  indexOfRowKey: (k) => int.parse((k as String).substring(1)),
                  header: null,
                  itemExtent: 40,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(200),
                      text: (r) => 'Row $r',
                    ),
                  ],
                  pinning: const MzTablePinning(leadingRowCount: 1),
                  rowReordering: MzRowReordering(
                    pickup: MzRowPickup.drag,
                    dragItems: (index) => [0, index],
                    onReorder: (e) {
                      if (e is MzRowReorderEnd) ends.add(e);
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final gesture = await tester.startGesture(
          const Offset(80, 60),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        for (var i = 0; i < 10; i++) {
          await gesture.moveBy(const Offset(0, 14));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(ends, hasLength(1));
        expect(ends.single.move, isNotNull);
        expect(ends.single.move!.indexes, [1]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets('P1-3: revealCell does not double-subtract multiple '
        'trailingWhenScrolledPast columns', (tester) async {
      final tableController = MzTableController();
      final hScroll = ScrollController();
      addTearDown(() {
        tableController.dispose();
        hScroll.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 200,
              child: MzTable.builder(
                rowCount: 3,
                rowKey: (r) => 'r$r',
                controller: tableController,
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: hScroll,
                ),
                columns: [
                  MzColumn(
                    id: 'c0',
                    title: 'C0',
                    width: const MzColumnWidth.fixed(100),
                    text: (r) => 'c0-$r',
                  ),
                  MzColumn(
                    id: 'c1',
                    title: 'C1',
                    width: const MzColumnWidth.fixed(100),
                    text: (r) => 'c1-$r',
                  ),
                  MzColumn(
                    id: 'c2',
                    title: 'C2',
                    width: const MzColumnWidth.fixed(100),
                    text: (r) => 'c2-$r',
                  ),
                  MzColumn(
                    id: 't1',
                    title: 'T1',
                    pin: MzColumnPin.trailingWhenScrolledPast,
                    width: const MzColumnWidth.fixed(100),
                    text: (r) => 't1-$r',
                  ),
                  MzColumn(
                    id: 't2',
                    title: 'T2',
                    pin: MzColumnPin.trailingWhenScrolledPast,
                    width: const MzColumnWidth.fixed(100),
                    text: (r) => 't2-$r',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(hScroll.offset, 0.0);
      unawaited(tableController.revealCell(0, 'c1'));
      await tester.pumpAndSettle();
      expect(hScroll.offset, 0.0);
    });

    test(
      'P1-4: sameSection and sameGroup do not cross leading/leadingScrollArea',
      () {
        final plan = MzColumnPlan(const [
          MzColumn(
            id: 'plainLead',
            title: 'PlainLead',
            pin: MzColumnPin.leading,
            width: MzColumnWidth.fixed(100),
            actions: {MzColumnAction.reorder},
          ),
          MzColumn(
            id: 'areaLead',
            title: 'AreaLead',
            pin: MzColumnPin.leadingScrollArea,
            width: MzColumnWidth.fixed(100),
            actions: {MzColumnAction.reorder},
          ),
          MzColumn(id: 'body', title: 'Body', width: MzColumnWidth.fixed(200)),
        ]);
        final solution = plan.solve(500);
        final shown = plan.displayLeavesAt(500);

        expect(
          mzCanReorder(
            plan,
            solution,
            shown[0],
            shown[1],
            MzColumnReorderBehavior.sameSection,
          ),
          isFalse,
        );
        expect(
          mzCanReorder(
            plan,
            solution,
            shown[0],
            shown[1],
            MzColumnReorderBehavior.sameGroup,
          ),
          isFalse,
        );
        expect(
          mzStepped(
            plan,
            solution,
            shown,
            shown[0],
            MzColumnReorderBehavior.sameSection,
            towardsStart: false,
          ),
          isNull,
        );
      },
    );

    testWidgets(
      'P1-5: hovering narrow headerBuilder column with columnMenu does not '
      'overflow',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 3,
                  columns: [
                    MzColumn(
                      id: 'narrow',
                      title: 'N',
                      width: const MzColumnWidth.fixed(16),
                      headerBuilder: (_) => const Text('N'),
                      text: (r) => '$r',
                    ),
                    MzColumn(
                      id: 'wide',
                      title: 'Wide',
                      width: const MzColumnWidth.fixed(200),
                      text: (r) => 'Row $r',
                    ),
                  ],
                  columnMenu: const MzColumnMenu(),
                  sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(8, 24));
        await tester.pumpAndSettle();

        final err = tester.takeException();
        await mouse.removePointer();
        expect(err, isNull);
      },
    );

    testWidgets('P2-1: Ctrl+Space respects MzColumnAction.select', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: MzTable.builder(
                controller: controller,
                rowCount: 3,
                columns: [
                  MzColumn(
                    id: 'locked',
                    title: 'Locked',
                    width: const MzColumnWidth.fixed(150),
                    actions: const {},
                    text: (r) => 'L$r',
                  ),
                  MzColumn(
                    id: 'normal',
                    title: 'Normal',
                    width: const MzColumnWidth.fixed(150),
                    text: (r) => 'N$r',
                  ),
                ],
                navigation: const MzTableNavigation.cells(),
                selection: const MzTableSelection.cells(columns: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(50, 70));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(controller.range.isColumnSelected('locked'), isFalse);

      // Selectable column still responds to Ctrl+Space.
      await tester.tapAt(const Offset(200, 70));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(controller.range.isColumnSelected('normal'), isTrue);
    });

    test(
      'P2-2: parseIsoDate rejects hour-24 timestamps with non-zero fractional '
      'seconds',
      () {
        expect(
          () => MzColumnType.parseIsoDate('2026-02-28T24:00:00.500'),
          throwsFormatException,
        );
        expect(
          () => MzColumnType.parseIsoDate('2026-02-28T24:00:00,001Z'),
          throwsFormatException,
        );
        expect(MzColumnType.parseIsoDate('2026-02-28T24:00:00.000'), isNotNull);
      },
    );
  });

  group('Blind QA Round 12 regressions', () {
    testWidgets('P0-1: MzCellStyle.gradient with AlignmentDirectional resolves '
        'textDirection without crashing paint()', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              rowCount: 1,
              columns: [
                MzColumn(
                  id: 'a',
                  title: 'A',
                  text: (r) => 'R$r',
                  cellStyle: const MzCellStyle(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.centerStart,
                      end: AlignmentDirectional.centerEnd,
                      colors: [Colors.red, Colors.blue],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'P0-2: default cellBuilder containing LayoutBuilder lays out cleanly '
      'without intrinsic-height crash',
      (tester) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 300,
              height: 200,
              child: MzTable.builder(
                rowCount: 1,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    cellBuilder: (context, cell) => LayoutBuilder(
                      builder: (context, constraints) =>
                          SizedBox(height: 64, child: Text('Row ${cell.row}')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Row 0'), findsOneWidget);
      },
    );

    testWidgets(
      'P0-3: adding row and activating cursor in same setState with '
      'MzPinBudget(minimizeFirst: true) does not call setState during build',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var rows = ['r0'];
        late StateSetter setOuter;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setOuter = setState;
                  return SizedBox(
                    width: 400,
                    height: 300,
                    child: MzTable.builder(
                      controller: ctrl,
                      rowCount: rows.length,
                      rowKey: (i) => rows[i],
                      dataVersion: rows,
                      pinning: const MzTablePinning(
                        budget: MzPinBudget(
                          minimizeFirst: true,
                          minBody: MzPinExtent.pixels(150),
                        ),
                      ),
                      editing: MzTableEditing(onEdit: (_) {}),
                      columns: [
                        MzColumn(
                          id: 'a',
                          title: 'A',
                          pin: MzColumnPin.leading,
                          width: const MzColumnWidth.fixed(150),
                          text: (r) => rows[r],
                          editor: (ctx, cell, draft) =>
                              MzCellTextEditor(cell: cell, draft: draft),
                        ),
                        MzColumn(
                          id: 'b',
                          title: 'B',
                          width: const MzColumnWidth.fixed(200),
                          text: (r) => 'B$r',
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        setOuter(() {
          rows = ['r0', 'r1'];
          ctrl.cursor.value = const MzCellPosition(
            row: 1,
            rowKey: 'r1',
            column: 'a',
            active: true,
          );
        });
        await tester.pump();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(ctrl.draft.cell?.rowKey, 'r1');
      },
    );

    testWidgets(
      'P0-4: external ListenableBuilder on controller.filterDraft does not '
      'crash during initState or didUpdateWidget',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var filterText = 'abc';
        late StateSetter setOuter;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setOuter = setState;
                  return Column(
                    children: [
                      ListenableBuilder(
                        listenable: ctrl.filterDraft('a'),
                        builder: (context, _) =>
                            Text('Filter: ${ctrl.filterDraft('a').text}'),
                      ),
                      Expanded(
                        child: MzTable.builder(
                          controller: ctrl,
                          rowCount: 1,
                          rowKey: (i) => 'r$i',
                          filtering: MzTableFiltering(
                            inputs: {
                              'a': MzColumnFilterInput(
                                columnId: 'a',
                                text: filterText,
                              ),
                            },
                            onChanged: (_) {},
                          ),
                          columns: [
                            MzColumn(id: 'a', title: 'A', text: (r) => 'A$r'),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(ctrl.filterDraft('a').text, 'abc');

        setOuter(() => filterText = 'xyz');
        await tester.pump();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(ctrl.filterDraft('a').text, 'xyz');
        expect(find.text('xyz'), findsOneWidget);
      },
    );

    testWidgets(
      'P0-5: removing edited row under MzDefaultTableController does not crash '
      'external ListenableBuilder on controller.draft',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var rows = ['r0', 'r1'];
        late StateSetter setOuter;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setOuter = setState;
                  return Column(
                    children: [
                      ListenableBuilder(
                        listenable: ctrl.draft,
                        builder: (context, _) =>
                            Text('Editing: ${ctrl.draft.cell?.rowKey}'),
                      ),
                      Expanded(
                        child: MzDefaultTableController(
                          controller: ctrl,
                          columnId: 'a',
                          child: MzTable.builder(
                            rowCount: rows.length,
                            rowKey: (i) => rows[i],
                            dataVersion: rows,
                            editing: MzTableEditing(onEdit: (_) {}),
                            columns: [
                              MzColumn(
                                id: 'a',
                                title: 'A',
                                text: (r) => rows[r],
                                editor: (ctx, cell, draft) =>
                                    MzCellTextEditor(cell: cell, draft: draft),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 'r0',
          column: 'a',
          active: true,
        );
        await tester.pumpAndSettle();
        expect(find.text('Editing: r0'), findsOneWidget);

        setOuter(() => rows = ['r1']);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(ctrl.draft.cell, isNull);
      },
    );

    testWidgets(
      'P1-1: driving widget cell measureHeight accounts for cell.style.padding',
      (tester) async {
        final childKey = GlobalKey();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 300,
              height: 200,
              child: MzTable.builder(
                rowCount: 1,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    drivesHeight: true,
                    cellStyle: const MzCellStyle(
                      padding: EdgeInsets.symmetric(
                        vertical: 24,
                        horizontal: 8,
                      ),
                    ),
                    cellBuilder: (context, row) => SizedBox(
                      key: childKey,
                      height: 40,
                      child: const Text('Tall'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final box = childKey.currentContext!.findRenderObject()! as RenderBox;
        expect(box.size.height, greaterThanOrEqualTo(40));
      },
    );

    testWidgets('P1-2: RenderMzTableRow re-lays out painted text when '
        'WidgetState.selected changes rowTextStyle', (tester) async {
      var selected = MzSelectedRows.none;
      final columns = [MzColumn(id: 'a', title: 'A', text: (r) => 'Hello $r')];
      late StateSetter setOuter;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MzTableTheme(
              data: MzTableThemeData(
                rowTextStyle: WidgetStateProperty.resolveWith(
                  (states) => TextStyle(
                    color: states.contains(WidgetState.selected)
                        ? const Color(0xFFFF0000)
                        : const Color(0xFF000000),
                  ),
                ),
              ),
              child: StatefulBuilder(
                builder: (context, setState) {
                  setOuter = setState;
                  return SizedBox(
                    width: 300,
                    height: 200,
                    child: MzTable.builder(
                      rowCount: 1,
                      rowKey: (i) => 'r$i',
                      dataVersion: 1,
                      selection: MzTableSelection.rows(
                        selected: selected,
                        onChanged: (_) {},
                      ),
                      columns: columns,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      RenderMzTableRow dataRow() => tester
          .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
          .firstWhere((r) => r.role == MzTableRowRole.data);

      expect(dataRow().baseTextStyle.color, const Color(0xFF000000));

      setOuter(() => selected = const MzSelectedRows({'r0'}));
      await tester.pump();
      expect(dataRow().baseTextStyle.color, const Color(0xFFFF0000));
    });
  });

  group('Blind QA Round 13 regressions', () {
    testWidgets(
      'P0-1: remounting or hot-swapping controller with stale draft does not '
      'notify sibling draft listeners during build',
      (tester) async {
        final ctrlA = MzTableController();
        final ctrlB = MzTableController();
        addTearDown(() {
          ctrlA.dispose();
          ctrlB.dispose();
        });
        final showTable = ValueNotifier<bool>(true);
        final activeCtrl = ValueNotifier<MzTableController>(ctrlA);
        addTearDown(() {
          showTable.dispose();
          activeCtrl.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  ListenableBuilder(
                    listenable: ctrlA.draft,
                    builder: (_, _) => Text('draftA:${ctrlA.draft.cell}'),
                  ),
                  Expanded(
                    child: ValueListenableBuilder<bool>(
                      valueListenable: showTable,
                      builder: (_, show, _) => show
                          ? ValueListenableBuilder<MzTableController>(
                              valueListenable: activeCtrl,
                              builder: (_, ctrl, _) => MzTable.builder(
                                controller: ctrl,
                                rowCount: 1,
                                rowKey: (r) => 'r$r',
                                columns: [
                                  MzColumn(
                                    id: 'a',
                                    title: 'A',
                                    width: const MzColumnWidth.fixed(100),
                                    text: (r) => 'r$r',
                                    editor: (ctx, cell, draft) =>
                                        MzCellTextEditor(
                                          cell: cell,
                                          draft: draft,
                                        ),
                                  ),
                                ],
                                editing: MzTableEditing(onEdit: (_) {}),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        ctrlA.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 'r0',
          column: 'a',
          active: true,
        );
        await tester.pumpAndSettle();

        // Detached endEdit + remount (didChangeDependencies).
        showTable.value = false;
        await tester.pumpAndSettle();
        expect(ctrlA.endEdit(cancel: true), isTrue);
        showTable.value = true;
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(ctrlA.draft.cell, isNull);

        // Hot-swap ctrlA -> ctrlB -> ctrlA with stale draft (didUpdateWidget).
        ctrlA.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 'r0',
          column: 'a',
          active: true,
        );
        await tester.pumpAndSettle();
        activeCtrl.value = ctrlB;
        await tester.pumpAndSettle();
        expect(ctrlA.endEdit(cancel: true), isTrue);
        activeCtrl.value = ctrlA;
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(ctrlA.draft.cell, isNull);
      },
    );

    testWidgets(
      'P0-2: MzEditMode.row cancel does not throw RangeError when onEdit '
      'removes the edited row',
      (tester) async {
        final delegate = _MutableTableDelegate(['r0', 'r1', 'r2']);
        addTearDown(delegate.dispose);
        final controller = MzTableController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable(
                controller: controller,
                delegate: delegate,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(100),
                    text: (r) => delegate.rows[r],
                    editor: (ctx, cell, draft) =>
                        MzCellTextEditor(cell: cell, draft: draft),
                  ),
                ],
                editing: MzTableEditing(
                  mode: MzEditMode.row,
                  onEdit: (event) {
                    if (event is MzCellEditEnd &&
                        event.reason == MzCellEditEndReason.escape) {
                      delegate.removeAt(2);
                    }
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        controller.cursor.value = const MzCellPosition(
          row: 2,
          rowKey: 'r2',
          column: 'a',
          active: true,
        );
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P0-3: pressCell does not throw RangeError when commitOpen shrinks rows',
      (tester) async {
        final delegate = _MutableTableDelegate(['r0', 'r1', 'r2']);
        addTearDown(delegate.dispose);
        final controller = MzTableController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable(
                controller: controller,
                delegate: delegate,
                navigation: const MzTableNavigation.cells(),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(150),
                    text: (r) => delegate.rows[r],
                    editor: (ctx, cell, draft) =>
                        MzCellTextEditor(cell: cell, draft: draft),
                  ),
                ],
                editing: MzTableEditing(
                  onEdit: (event) {
                    if (event is MzCellEditEnd) delegate.setRows(['r0']);
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        controller.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 'r0',
          column: 'a',
          active: true,
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.byType(MzTable));
        await tester.tapAt(topLeft + const Offset(50, 164));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P0-4: onRowSecondaryTap removing row synchronously does not crash '
      'context menu',
      (tester) async {
        final delegate = _MutableTableDelegate(['r0', 'r1']);
        addTearDown(delegate.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable(
                delegate: delegate,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(200),
                    text: (r) => delegate.rows[r],
                  ),
                ],
                gestures: MzTableGestures(
                  onRowSecondaryTap: (d) {
                    delegate.removeAt(d.index);
                    return .forwarded;
                  },
                ),
                contextMenuBuilder: (_, details) => MzTableContextMenu(
                  details: details,
                  sections: [
                    [ContextMenuButtonItem(label: 'Item', onPressed: () {})],
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.byType(MzTable));
        await tester.tapAt(
          topLeft + const Offset(40, 116),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P0-5: onReorderStart shrinking Listenable delegate does not crash '
      'MzDragCopy',
      (tester) async {
        final delegate = _MutableTableDelegate([
          'G:A',
          'r1',
          'r2',
          'r3',
        ], grouped: true);
        addTearDown(delegate.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable(
                delegate: delegate,
                itemExtent: 40,
                grouping: MzTableGrouping(
                  groupedColumns: const ['a'],
                  onExpansionChanged: (_) {},
                ),
                rowReordering: MzRowReordering(
                  pickup: MzRowPickup.drag,
                  onReorder: (e) {
                    if (e is MzRowReorderStart) {
                      delegate.setRows(['G:A', 'r1']);
                    }
                  },
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(200),
                    text: (r) => delegate.rows[r],
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.byType(MzTable));
        final g = await tester.startGesture(
          topLeft + const Offset(50, 188),
          kind: PointerDeviceKind.mouse,
        );
        for (var i = 0; i < 6; i++) {
          await g.moveBy(const Offset(0, -10));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await g.cancel();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'P1-1: column-selected bottom row repaints when new row is appended',
      (tester) async {
        final delegate = _MutableTableDelegate(['r0', 'r1']);
        addTearDown(delegate.dispose);
        final controller = MzTableController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable(
                controller: controller,
                delegate: delegate,
                itemExtent: 40,
                selection: const MzTableSelection.columns(),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(120),
                    text: (r) => delegate.rows[r],
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.byType(MzTable));
        await tester.tapAt(topLeft + const Offset(40, 20));
        await tester.pumpAndSettle();

        final row1 = tester
            .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
            .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 1);
        expect(row1.debugNeedsPaint, isFalse);

        delegate.setRows(['r0', 'r1', 'r2']);
        tester.binding.buildOwner!.buildScope(tester.binding.rootElement!);
        expect(row1.cursorMarks?.rowCount, 3);
        expect(row1.debugNeedsPaint, isTrue);
      },
    );

    testWidgets(
      'P1-2: header select-all checkbox is unchecked when filtered to 0 rows',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable.builder(
                rowCount: 0,
                selection: MzTableSelection.rows(
                  selected: const MzSelectedRows({'r0'}),
                  onChanged: (_) {},
                  checkboxColumn: const MzCheckboxColumn(),
                ),
                columns: const [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: MzColumnWidth.fixed(100),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final node = tester.getSemantics(
          find.bySemanticsLabel('Select all rows'),
        );
        expect(node.flagsCollection.isChecked, isNot(CheckedState.isTrue));
        semantics.dispose();
      },
    );

    testWidgets(
      'hiding, removing, or group-collapsing fill-drag source column cancels '
      'drag and shrinking rowCount clamps active fill preview',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final fills = <MzCellFill>[];
        var rowCount = 6;
        var hideA = false;
        var removeA = false;
        var collapseGroup = false;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 360,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    return MzTable.builder(
                      rowCount: rowCount,
                      rowKey: (i) => i,
                      controller: controller,
                      itemExtent: 36,
                      navigation: const MzTableNavigation.cells(),
                      selection: const MzTableSelection.cells(),
                      editing: MzTableEditing(
                        onFill: fills.add,
                        onEdit: (_) {},
                      ),
                      columns: [
                        MzColumnGroup(
                          id: 'grp',
                          label: 'Group',
                          collapsible: true,
                          expanded: !collapseGroup,
                          children: [
                            MzColumn(
                              id: 'lead',
                              title: 'Lead',
                              width: const MzColumnWidth.fixed(100),
                              text: (r) => 'l$r',
                            ),
                            if (!removeA)
                              MzColumn(
                                id: 'a',
                                title: 'A',
                                hidden: hideA,
                                groupShow: MzColumnGroupShow.open,
                                width: const MzColumnWidth.fixed(100),
                                text: (r) => 'a$r',
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );

        MzCellRange? fillPreview() => MzTableScope.eventOf(
          tester.element(find.byType(RawMzTableRow).first),
        ).cursorMarks?.fillPreview?.value;

        RenderMzTableRow dataRow0() => tester.allRenderObjects
            .whereType<RenderMzTableRow>()
            .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);

        Future<TestGesture> startFillOnRow0DownToRow(int targetRow) async {
          final row0 = dataRow0();
          // Column 'a' spans x=100..200.
          await tester.tapAt(row0.localToGlobal(const Offset(140, 18)));
          await tester.pump();
          final corner = row0.localToGlobal(const Offset(198, 34));
          final drag = await tester.startGesture(corner);
          await tester.pump();
          await drag.moveTo(corner + Offset(0, 36.0 * targetRow));
          await tester.pump();
          expect(controller.client!.hasActiveDrag, isTrue);
          expect(fillPreview(), isNotNull);
          return drag;
        }

        // 1. Partial rowCount shrink clamps fillPreview focus row cleanly.
        final dragClamp = await startFillOnRow0DownToRow(4);
        expect(fillPreview()!.focusRow, 4);
        rebuild(() => rowCount = 3);
        await tester.pump();
        expect(controller.client!.hasActiveDrag, isTrue);
        expect(fillPreview()!.focusRow, 2);
        await dragClamp.up();
        await tester.pump();
        expect(fills, hasLength(1));
        expect(fills.single.target.rows, (0, 2));
        fills.clear();

        // Restore row count.
        rebuild(() => rowCount = 6);
        await tester.pump();

        // 2. Hiding the source column cancels the active fill drag.
        final dragHide = await startFillOnRow0DownToRow(2);
        rebuild(() => hideA = true);
        await tester.pump();
        expect(controller.client!.hasActiveDrag, isFalse);
        expect(fillPreview(), isNull);
        await dragHide.up();
        await tester.pump();
        expect(fills, isEmpty);

        rebuild(() => hideA = false);
        await tester.pump();

        // 3. Collapsing the source column's group cancels the active fill drag.
        final dragCollapse = await startFillOnRow0DownToRow(2);
        rebuild(() => collapseGroup = true);
        await tester.pump();
        expect(controller.client!.hasActiveDrag, isFalse);
        expect(fillPreview(), isNull);
        await dragCollapse.up();
        await tester.pump();
        expect(fills, isEmpty);

        rebuild(() => collapseGroup = false);
        await tester.pump();

        // 4. Removing the source column cancels the active fill drag.
        final dragRemove = await startFillOnRow0DownToRow(2);
        rebuild(() => removeA = true);
        await tester.pump();
        expect(controller.client!.hasActiveDrag, isFalse);
        expect(fillPreview(), isNull);
        await dragRemove.up();
        await tester.pump();
        expect(fills, isEmpty);
      },
    );
  });
}

class _MutableTableDelegate extends MzTableDelegate with ChangeNotifier {
  _MutableTableDelegate(this.rows, {this.grouped = false});

  List<String> rows;
  final bool grouped;

  void removeAt(int index) {
    rows = [...rows]..removeAt(index);
    notifyListeners();
  }

  void setRows(List<String> next) {
    rows = next;
    notifyListeners();
  }

  @override
  int get rowCount => rows.length;

  @override
  Object? rowKey(int index) => rows[index];

  @override
  int? indexOfRowKey(Object key) {
    final i = rows.indexOf(key as String);
    return i < 0 ? null : i;
  }

  @override
  MzTableRowKind rowKindAt(int index) => grouped && rows[index].startsWith('G:')
      ? const MzTableRowKind.group(level: 0)
      : MzTableRowKind.row;
}

class _StaticBarMarks extends MzCellMarks with ChangeNotifier {
  _StaticBarMarks(this.markedColumns, this._bar);

  @override
  final Set<Object> markedColumns;
  final MzCellBar _bar;

  @override
  MzCellBar? barAt(Object rowKey, Object columnId) => _bar;
}
