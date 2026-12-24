import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column.dart' show mzLeavesOf;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_table_app_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz table app row', () {
    testWidgets('API-1a: a row built just before its table, in the same '
        'frame, scrolls with it', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final columns = _columns();
      final plan = MzColumnPlan(columns);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SizedBox(
              width: 400,
              height: 400,
              child: MzTableHorizontalScroll(
                plans: [plan],
                controller: scroll,
                child: Column(
                  children: [
                    MzTableRow(plan: plan, index: 70, height: 40),
                    Expanded(
                      child: MzTable.builder(rowCount: 50, columns: columns),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      scroll.jumpTo(100);
      await tester.pump();
      // The app row's widget cell and the table's rows move together.
      expect(tester.getTopLeft(find.text('w70')).dx, 240 - 100);
      expect(tester.getTopLeft(find.text('w0')).dx, 240 - 100);
    });

    testWidgets('API-1b: a row whose table goes away rebuilds fine', (
      tester,
    ) async {
      final columns = _columns();
      final plan = MzColumnPlan(columns);
      final showTable = ValueNotifier(true);
      addTearDown(showTable.dispose);
      final rowTick = ValueNotifier(0);
      addTearDown(rowTick.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SizedBox(
              width: 400,
              height: 400,
              child: MzTableHorizontalScroll(
                plans: [plan],
                child: Column(
                  children: [
                    Expanded(
                      child: ValueListenableBuilder<bool>(
                        valueListenable: showTable,
                        builder: (_, show, _) => show
                            ? MzTable.builder(rowCount: 50, columns: columns)
                            : const SizedBox(),
                      ),
                    ),
                    ValueListenableBuilder<int>(
                      valueListenable: rowTick,
                      builder: (_, tick, _) =>
                          MzTableRow(plan: plan, height: 40 + tick.toDouble()),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      showTable.value = false;
      await tester.pump();
      expect(tester.takeException(), isNull);
      rowTick.value = 1;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(MzTableRow)).height, 41);
    });

    testWidgets('API-1c: with no scroll above, the row shows the start of '
        'its columns', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                child: MzTableRow(plan: MzColumnPlan(_columns()), height: 40),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(tester.getTopLeft(find.text('w0')).dx, 240);
      // A sideways drag scrolls nothing: the row takes no input.
      await tester.drag(find.text('w0'), const Offset(-100, 0));
      await tester.pump();
      expect(tester.getTopLeft(find.text('w0')).dx, 240);
    });

    testWidgets('the header and cells forms; pinned columns stay put', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final plan = MzColumnPlan(_columns());
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                child: MzTableHorizontalScroll(
                  plans: [plan],
                  controller: scroll,
                  child: Column(
                    children: [
                      MzTableRow.header(plan: plan),
                      MzTableRow.cells(
                        plan: plan,
                        cellBuilder: (_, column) => Text('cell ${column.id}'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      scroll.jumpTo(60);
      await tester.pump();
      expect(tester.getTopLeft(find.text('cell c0')).dx, 0);
      expect(tester.getTopLeft(find.text('cell c1')).dx, 120 - 60);
      // The header row is a node of its own (a table of one row).
      expect(tester.getSemantics(find.byType(MzTableRow).first), isNotNull);
    });

    test('its diagnostics name the plan, the form and the height', () {
      final plan = MzColumnPlan(_columns());
      final row = MzTableRow(plan: plan, index: 3, height: 30);
      final text = row.toDiagnosticsNode().toStringDeep();
      expect(text, contains('role: data'));
      expect(text, contains('index: 3'));
      expect(text, contains('height: 30.0'));
      expect(
        MzTableRow.header(plan: plan).toDiagnosticsNode().toStringDeep(),
        contains('role: header'),
      );
    });
  });

  group('auto height', () {
    group('on its own', () {
      Widget alone({required bool autoHeight, double? height}) => Column(
        children: [
          MzTableRow.cells(
            plan: MzColumnPlan(_m1Columns()),
            height: height,
            autoHeight: autoHeight,
            cellBuilder: (context, column) => column.id == 'b'
                ? const SizedBox(key: ValueKey('tall'), height: _tall)
                : null,
            cellText: (column) => column.id == 'b' ? null : 'x',
          ),
        ],
      );

      testWidgets('grows to its tallest cell, never under its height', (
        tester,
      ) async {
        await pumpTable(tester, alone(autoHeight: true));
        final row = find.byType(RawMzTableRow);
        expect(tester.getSize(row).height, _tall);
        expect(
          tester.getSize(find.byKey(const ValueKey('tall'))).height,
          _tall,
        );
        await pumpTable(tester, alone(autoHeight: true, height: 80));
        expect(tester.getSize(row).height, 80);
      });

      testWidgets('without autoHeight it keeps the theme height', (
        tester,
      ) async {
        await pumpTable(tester, alone(autoHeight: false));
        expect(tester.getSize(find.byType(RawMzTableRow)).height, _row);
        expect(tester.takeException(), isNull);
      });

      testWidgets('painted text wraps to its column lines', (tester) async {
        await pumpTable(
          tester,
          Column(
            children: [
              MzTableRow.cells(
                plan: MzColumnPlan([
                  const MzColumn(
                    id: 'a',
                    width: MzColumnWidth.fixed(100),
                    maxLines: null,
                  ),
                ]),
                autoHeight: true,
                cellText: (_) => 'one two three four five six seven eight',
              ),
            ],
          ),
        );
        final row = renderRow(tester, find.byType(RawMzTableRow));
        expect(row.size.height, greaterThan(_row));
        expect(row.debugTextRects['a']!.height, greaterThan(14 * 2));
      });
    });

    group('among the table rows', () {
      testWidgets('the list measures it; the rows after it follow', (
        tester,
      ) async {
        await _pump(
          tester,
          _App(
            (context) => _autoRow(
              context,
              cellBuilder: (context, column) =>
                  column.id == 'b' ? const SizedBox(height: _tall) : null,
            ),
          ),
        );
        expect(tester.getSize(_appRow()).height, _tall);
        // Under the 30 px header: row 0, the app row, then row 2.
        expect(_top(tester, 2), _row + _row + _tall);
        expect(tester.getSize(dataRow(2)).height, _row);
      });

      testWidgets('a column that drives no data row height still grows it', (
        tester,
      ) async {
        await _pump(
          tester,
          _App(
            (context) => _autoRow(
              context,
              cellBuilder: (context, column) =>
                  column.id == 'c' ? const SizedBox(height: _tall) : null,
            ),
          ),
        );
        expect(tester.getSize(_appRow()).height, _tall);
        expect(tester.getSize(dataRow(2)).height, _row);
      });

      testWidgets('a cell out of the column window grows it too; a sideways '
          'scroll keeps its height', (tester) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await pumpTable(
          tester,
          MzTable(
            delegate: MzTableBuilderDelegate(
              rowCount: 3,
              rowKindAt: (i) =>
                  i == 1 ? MzTableRowKind.custom : MzTableRowKind.row,
              specialRowBuilder: (context, index, kind) => _autoRow(
                context,
                cellBuilder: (context, column) =>
                    column.id == 'c19' ? const SizedBox(height: _tall) : null,
              ),
            ),
            columns: [
              for (var c = 0; c < 20; c++)
                MzColumn(
                  id: 'c$c',
                  width: const MzColumnWidth.fixed(150),
                  text: (i) => 'c$c r$i',
                ),
            ],
            horizontalDetails: ScrollableDetails.horizontal(
              controller: horizontal,
            ),
            performance: const MzTablePerformance(columnCacheExtent: 0),
          ),
        );
        // c19 starts at 2850, far past the 600 px view.
        expect(tester.getSize(_appRow()).height, _tall);
        horizontal.jumpTo(600);
        await tester.pump();
        expect(tester.getSize(_appRow()).height, _tall);
        expect(_top(tester, 2), _row + _row + _tall);
      });

      testWidgets('a table that fixes its rows fixes the app row too, unless '
          'itemExtentBuilder leaves it to its content', (tester) async {
        Widget cells(BuildContext context) => _autoRow(
          context,
          cellBuilder: (context, column) =>
              column.id == 'b' ? const SizedBox(height: _tall) : null,
        );
        await _pump(tester, _App(cells, itemExtent: 40));
        expect(tester.getSize(_appRow()).height, 40);
        await pumpTable(
          tester,
          MzTable(
            delegate: MzTableBuilderDelegate(
              rowCount: 3,
              rowKindAt: (i) =>
                  i == 1 ? MzTableRowKind.custom : MzTableRowKind.row,
              specialRowBuilder: (context, index, kind) => cells(context),
            ),
            columns: _m1Columns(),
            itemExtentBuilder: (i) => i == 1 ? null : 40,
          ),
        );
        expect(tester.getSize(_appRow()).height, _tall);
        expect(tester.getSize(dataRow(2)).height, 40);
        expect(_top(tester, 2), _row + 40 + _tall);
      });

      testWidgets('a column edge resizes over the app row; the row follows '
          'the preview and wraps again at the applied width', (tester) async {
        final app = await _pump(
          tester,
          _App(
            (context) => _autoRow(
              context,
              cellBuilder: (context, column) =>
                  column.id == 'a' ? _note() : null,
            ),
          ),
        );
        final note = find.byKey(const ValueKey('note'));
        // At 100 the note is one line: the theme's height holds the row.
        expect(tester.getSize(_appRow()).height, _row);
        // a's edge at x 100, grabbed in the app row's middle.
        final rowCenter = tester.getCenter(_appRow()).dy;
        final gesture = await tester.startGesture(
          Offset(99, rowCenter),
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveBy(const Offset(-30, 0));
        await tester.pump();
        expect(app.resizes.first, isA<MzColumnResizeStart>());
        // The preview: the app row's cell is 70 wide, the note wraps and
        // the row grows to it, the data rows' cells move with it.
        expect(tester.getSize(note).width, 70);
        expect(tester.getSize(_appRow()).height, greaterThan(_row));
        expect(cellRect(tester, dataRow(2), 'b')!.left, 70);
        // Past the minimum the width stops at 50.
        await gesture.moveBy(const Offset(-100, 0));
        await tester.pump();
        expect(tester.getSize(note).width, 50);
        await gesture.up();
        await tester.pump(kDoubleTapTimeout);
        expect(app.resizes.last, isA<MzColumnResizeEnd>());
        expect(app.widthOf('a'), 50);
        expect(tester.getSize(note).width, 50);
        final wrapped = tester.getSize(_appRow()).height;
        expect(wrapped, greaterThan(_row));
        expect(_top(tester, 2), _row + _row + wrapped);
      });

      testWidgets('the resize line runs down the column over the app row', (
        tester,
      ) async {
        await _pump(
          tester,
          _App(
            (context) => _autoRow(
              context,
              cellBuilder: (context, column) =>
                  column.id == 'b' ? const SizedBox(height: _tall) : null,
            ),
          ),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        // a's edge in the app row: the resize cursor, as in a data row.
        await mouse.addPointer(
          location: Offset(99, tester.getCenter(_appRow()).dy),
        );
        await tester.pump();
        expect(
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
          SystemMouseCursors.resizeColumn,
        );
      });

      testWidgets('a header drag moves the column in the app row', (
        tester,
      ) async {
        final app = await _pump(
          tester,
          _App(
            (context) => _autoRow(
              context,
              cellBuilder: (context, column) =>
                  Text('app ${column.id}', key: ValueKey('app ${column.id}')),
            ),
          ),
        );
        double left(String id) =>
            tester.getTopLeft(find.byKey(ValueKey('app $id'))).dx;
        expect([left('a'), left('b'), left('c')], [0, 100, 200]);
        // Ha over the middle of Hc: the rows show a at its drop place.
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Ha')),
          kind: PointerDeviceKind.mouse,
        );
        for (var i = 0; i < 25; i++) {
          await gesture.moveBy(const Offset(10, 0));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(left('a'), 200);
        expect(left('a'), cellRect(tester, dataRow(2), 'a')!.left);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(app.moves.last, isA<MzColumnReorderEnd>());
        expect(app.ids, ['b', 'c', 'a']);
        expect([left('b'), left('c'), left('a')], [0, 100, 200]);
      });

      testWidgets('a row drag handle in the app row moves it', (tester) async {
        final app = await _pump(
          tester,
          _App(
            (context) => _autoRow(
              context,
              cellBuilder: (context, column) => switch (column.id) {
                MzRowReordering.handleColumnId => const MzRowDragHandle(
                  key: ValueKey('grip'),
                  child: SizedBox.expand(),
                ),
                'b' => const SizedBox(height: _tall),
                _ => null,
              },
            ),
            rowHandles: true,
          ),
        );
        expect(tester.getSize(_appRow()).height, _tall);
        final grip = find.byKey(const ValueKey('grip'));
        expect(grip, findsOneWidget);
        // The 60 px app row down past rows 2 and 3, to the end.
        final gesture = await tester.startGesture(
          tester.getCenter(grip),
          kind: PointerDeviceKind.mouse,
        );
        for (var i = 0; i < 16; i++) {
          await gesture.moveBy(const Offset(0, 10));
          await tester.pump();
        }
        await gesture.up();
        await tester.pumpAndSettle();
        final end = app.rowMoves.single;
        expect(end.from, 1);
        expect(end.to, 3);
        expect(end.move?.before?.key, 3);
        expect(end.move?.after, isNull);
      });

      testWidgets('a cell spanning columns measures at its span', (
        tester,
      ) async {
        Widget cells(BuildContext context, int span) => _autoRow(
          context,
          cellBuilder: (context, column) => column.id == 'a' ? _note() : null,
          columnSpan: (column) => column.id == 'a' ? span : 1,
        );
        final app = _App((context) => cells(context, 1));
        await _pump(tester, app);
        final note = find.byKey(const ValueKey('note'));
        // Narrow a to 60: alone the note wraps; spanning a and b it fits.
        final gesture = await tester.startGesture(
          Offset(99, tester.getCenter(dataRow(0)).dy),
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveBy(const Offset(-40, 0));
        await gesture.up();
        await tester.pump(kDoubleTapTimeout);
        expect(app.widthOf('a'), 60);
        expect(tester.getSize(_appRow()).height, greaterThan(_row));
        await pumpTable(
          tester,
          MzTable(
            delegate: MzTableBuilderDelegate(
              rowCount: 3,
              rowKindAt: (i) =>
                  i == 1 ? MzTableRowKind.custom : MzTableRowKind.row,
              specialRowBuilder: (context, index, kind) => cells(context, 2),
            ),
            columns: app.columns,
          ),
        );
        expect(tester.getSize(note).width, 160);
        expect(tester.getSize(_appRow()).height, _row);
      });
    });
  });

  group('cells', () {
    testWidgets('MzTableRow.cells draws a custom row in the table columns', (
      tester,
    ) async {
      await pumpTable(
        tester,
        _customRowTable(
          (context) => MzTableRow.cells(
            plan: MzSliverTable.planOf(context),
            cellBuilder: (context, column) =>
                Text('add ${column.id}', key: ValueKey('add ${column.id}')),
            columnSpan: (column) => column.id == 'name' ? 2 : 1,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('add name'), findsOneWidget);
      // Name spans name and city; age keeps its own cell.
      expect(find.text('add city'), findsNothing);
      expect(find.text('add age'), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(const ValueKey('add age'))).dx, 200);
      expect(tester.getSize(find.byKey(const ValueKey('add name'))).width, 200);
      expect(tester.getSize(_m2AppRow()).height, 30);
    });

    testWidgets('painted cells by default: text and no widget', (tester) async {
      await pumpTable(
        tester,
        _customRowTable(
          (context) => MzTableRow.cells(
            plan: MzSliverTable.planOf(context),
            cellText: (column) => column.id == 'age' ? null : '+ ${column.id}',
            columnSpan: (column) => column.id == 'name' ? 2 : 1,
          ),
          itemExtent: null,
        ),
      );
      final row = renderRow(tester, _m2AppRow());
      expect(row.debugCellTexts, {'name': '+ name'});
      expect(_widgetCells(tester), 0);
      // The merged cell covers name and city, at the data rows' height.
      expect(row.debugCellRects['name']!.width, 200);
      expect(row.size.height, renderRow(tester, dataRow(0)).size.height);
    });

    testWidgets('the text first, a widget only where the row has none (as '
        'legacy: painter, else builder)', (tester) async {
      var asked = <Object>[];
      await pumpTable(
        tester,
        _customRowTable(
          (context) => MzTableRow.cells(
            plan: MzSliverTable.planOf(context),
            cellText: (column) =>
                column.id == 'city' ? null : 'text ${column.id}',
            cellBuilder: (context, column) {
              asked.add(column.id);
              return Text('${column.id} widget');
            },
          ),
        ),
      );
      // The builder is asked for the cell without text alone.
      expect(asked, ['city']);
      expect(find.text('name widget'), findsNothing);
      expect(find.text('city widget'), findsOneWidget);
      expect(_widgetCells(tester), 1);
      asked = [];
      final row = renderRow(tester, _m2AppRow());
      expect(row.debugCellTexts, {'name': 'text name', 'age': 'text age'});
      final city = tester.getTopLeft(find.text('city widget')).dx;
      expect(city, inInclusiveRange(100, 199));
    });

    testWidgets('cellFormat styles a painted cell over the column', (
      tester,
    ) async {
      await pumpTable(
        tester,
        _customRowTable(
          (context) => MzTableRow.cells(
            plan: MzSliverTable.planOf(context),
            cellText: (column) => '${column.id}',
            cellFormat: (column) => column.id == 'age'
                ? const MzCellStyle(
                    alignment: AlignmentDirectional.centerEnd,
                    padding: EdgeInsets.symmetric(horizontal: 4),
                  )
                : null,
          ),
        ),
      );
      final age = textRect(tester, _m2AppRow(), 'age')!;
      final name = textRect(tester, _m2AppRow(), 'name')!;
      // End-aligned inside its 4 px padding; name keeps the start.
      expect(age.right, moreOrLessEquals(300 - 4, epsilon: 0.5));
      expect(name.left, moreOrLessEquals(8, epsilon: 0.5));
    });

    testWidgets('the row keeps to the pinned regions and the sideways '
        'scroll of the data rows', (tester) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await pumpTable(
        tester,
        _customRowTable(
          (context) => MzTableRow.cells(
            plan: MzSliverTable.planOf(context),
            cellText: (column) => column.id == 'c1' ? null : 'app ${column.id}',
            cellBuilder: (context, column) => const Text('app widget'),
          ),
          columns: _wideColumns(),
          horizontal: horizontal,
        ),
      );
      void expectAligned() {
        for (final id in ['lead', 'c0', 'c1', 'c2', 'tail']) {
          expect(
            cellRect(tester, _m2AppRow(), id)?.left,
            cellRect(tester, dataRow(0), id)?.left,
            reason: id,
          );
        }
        expect(
          tester.getTopLeft(find.text('app widget')).dx,
          moreOrLessEquals(
            cellRect(tester, dataRow(0), 'c1')!.left,
            epsilon: 9,
          ),
        );
      }

      expectAligned();
      final lead = cellRect(tester, _m2AppRow(), 'lead')!.left;
      final tail = cellRect(tester, _m2AppRow(), 'tail')!.left;
      horizontal.jumpTo(120);
      await tester.pump();
      expectAligned();
      // The pins stay put; the body moved.
      expect(cellRect(tester, _m2AppRow(), 'lead')!.left, lead);
      expect(cellRect(tester, _m2AppRow(), 'tail')!.left, tail);
      expect(
        cellRect(tester, _m2AppRow(), 'c2')!.left,
        cellRect(tester, dataRow(0), 'c2')!.left,
      );
    });

    testWidgets('right to left, the row mirrors as the data rows do', (
      tester,
    ) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await pumpTable(
        tester,
        _customRowTable(
          (context) => MzTableRow.cells(
            plan: MzSliverTable.planOf(context),
            cellText: (column) => 'app ${column.id}',
            columnSpan: (column) => column.id == 'c0' ? 2 : 1,
          ),
          columns: _wideColumns(),
          horizontal: horizontal,
        ),
        direction: TextDirection.rtl,
      );
      horizontal.jumpTo(60);
      await tester.pump();
      for (final id in ['lead', 'c2', 'tail']) {
        expect(
          cellRect(tester, _m2AppRow(), id)?.left,
          cellRect(tester, dataRow(0), id)?.left,
          reason: id,
        );
      }
      // The merged cell covers c0 and c1, ending where c1 ends.
      expect(
        cellRect(tester, _m2AppRow(), 'c0')!.left,
        cellRect(tester, dataRow(0), 'c1')!.left,
      );
    });

    testWidgets('new columns: the row follows the table plan', (tester) async {
      var width = 100.0;
      late StateSetter update;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return _customRowTable(
              (context) => MzTableRow.cells(
                plan: MzSliverTable.planOf(context),
                cellText: (column) => '${column.id}',
              ),
              columns: [
                MzColumn(
                  id: 'name',
                  width: MzColumnWidth.fixed(width),
                  text: (r) => _people[r].$1,
                ),
                MzColumn(
                  id: 'city',
                  width: const MzColumnWidth.fixed(100),
                  text: (r) => _people[r].$2,
                ),
              ],
            );
          },
        ),
      );
      expect(cellRect(tester, _m2AppRow(), 'city')!.left, 100);
      update(() => width = 160);
      await tester.pump();
      expect(cellRect(tester, _m2AppRow(), 'city')!.left, 160);
      expect(cellRect(tester, dataRow(0), 'city')!.left, 160);
    });

    testWidgets('a row of another plan inside a table keeps its own scope', (
      tester,
    ) async {
      final own = MzColumnPlan([
        MzColumn(
          id: 'x',
          width: const MzColumnWidth.fixed(70),
          text: (_) => 'x',
        ),
        MzColumn(
          id: 'y',
          width: const MzColumnWidth.fixed(70),
          text: (_) => 'y',
        ),
      ]);
      await pumpTable(
        tester,
        _customRowTable(
          (context) =>
              MzTableRow.cells(plan: own, cellText: (c) => 'own ${c.id}'),
        ),
      );
      expect(tester.takeException(), isNull);
      // A footer-role row of its own plan (an app row outside the table's).
      final row = find.byWidgetPredicate(
        (w) => w is RawMzTableRow && w.role == MzTableRowRole.footer,
      );
      expect(renderRow(tester, row).debugCellTexts, {
        'x': 'own x',
        'y': 'own y',
      });
      expect(cellRect(tester, row, 'y')!.left, 70);
    });

    testWidgets('the mouse over the row paints the theme hovered layer', (
      tester,
    ) async {
      const hovered = Color(0xff13579b);
      await pumpTable(
        tester,
        _customRowTable(
          (context) => MzTableRow.cells(
            plan: MzSliverTable.planOf(context),
            cellText: (column) => column.id == 'name' ? 'app' : null,
          ),
        ),
        theme: const MzTableThemeData(
          dataRowHeight: 30,
          rowDecoration: WidgetStateProperty.fromMap({
            WidgetState.hovered: MzRowDecoration(color: hovered),
          }),
        ),
      );
      final row = renderRow(tester, _m2AppRow());
      final center = tester.getCenter(_m2AppRow());
      expect(row, isNot(paints..rect(color: hovered)));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: center);
      await tester.pump();
      expect(row, paints..rect(color: hovered));
      // Off the row: the data row below takes the table's hover, the app row
      // lets its layer go.
      await mouse.moveTo(center + const Offset(0, 30));
      await tester.pump();
      expect(row, isNot(paints..rect(color: hovered)));
    });

    testWidgets('the row draws none of the border lines, as legacy app rows', (
      tester,
    ) async {
      const line = Color(0xff00ff00);
      await pumpTable(
        tester,
        _customRowTable(
          (context) => MzTableRow.cells(
            plan: MzSliverTable.planOf(context),
            cellText: (column) => '${column.id}',
          ),
        ),
        theme: const MzTableThemeData(
          dataRowHeight: 30,
          border: MzTableBorder.horizontal(BorderSide(color: line)),
        ),
      );
      expect(renderRow(tester, dataRow(0)), paints..rect(color: line));
      expect(renderRow(tester, _m2AppRow()), isNot(paints..rect(color: line)));
    });

    testWidgets('semanticsLabel is the row node label', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpTable(
        tester,
        _customRowTable(
          (context) => MzTableRow.cells(
            plan: MzSliverTable.planOf(context),
            cellText: (column) => column.id == 'name' ? 'Add line' : null,
            semanticsLabel: 'New order line',
          ),
        ),
      );
      expect(find.semantics.byLabel('New order line'), findsOneWidget);
      expect(find.semantics.byLabel('Add line'), findsOneWidget);
      semantics.dispose();
    });
  });

  group('cost', () {
    testWidgets('a group row with cells builds no more than a data row', (
      tester,
    ) async {
      final data = await _measure(tester, _Rows.data);
      final group = await _measure(tester, _Rows.groupCells);
      for (final action in _actions) {
        final d = data[action]!;
        final g = group[action]!;
        final reason = '$action: data $d, group cells $g';
        expect(g.builds, lessThanOrEqualTo(d.builds), reason: reason);
        expect(g.cellBuilds, lessThanOrEqualTo(d.cellBuilds), reason: reason);
        // As legacy's (its painter, else its builder), an app row asks each
        // cell's text first: one more read per widget cell it builds.
        expect(
          g.text,
          lessThanOrEqualTo(d.text + g.cellBuilds),
          reason: reason,
        );
        expect(g.rowLayouts, lessThanOrEqualTo(d.rowLayouts), reason: reason);
        // The group row's slot and the MzTableRow, once per row laid out
        // anew or updated by the table's build (contract A5: the app's
        // builder builds its row again on every table build, as
        // `ListView.builder`'s), O(rows on screen).
        expect(
          g.wrappers,
          lessThanOrEqualTo(2 * math.max(g.rowLayouts, g.rows)),
          reason: reason,
        );
      }
      // The row builds stay O(visible), and the actions that bring no new
      // row build none.
      for (final action in ['sideways one column', 'mouse over the rows']) {
        expect(group[action]!.cellBuilds, 0, reason: action);
        expect(group[action]!.wrappers, 0, reason: action);
      }
      // A parent rebuild builds each row on screen once again and lays out
      // none (A5).
      final rebuild = group['parent rebuild']!;
      expect(rebuild.rowLayouts, 0);
      expect(rebuild.cellBuilds, lessThanOrEqualTo(rebuild.rows));
      expect(rebuild.wrappers, lessThanOrEqualTo(2 * rebuild.rows));
      expect(group['mount']!.rowLayouts, lessThan(visibleRows * 2));
    });

    // Review item 54: the custom rows an app sizes to their content cost
    // what data rows that size to theirs cost.
    testWidgets('a content-sized custom row builds no more than a '
        'content-sized data row', (tester) async {
      final data = await _measure(tester, _Rows.data);
      final custom = await _measure(tester, _Rows.customAuto);
      for (final action in _actions) {
        final d = data[action]!;
        final c = custom[action]!;
        final reason = '$action: data $d, custom $c';
        expect(c.builds, lessThanOrEqualTo(d.builds), reason: reason);
        expect(c.cellBuilds, lessThanOrEqualTo(d.cellBuilds), reason: reason);
        // It measures its cells in every column, out of the column window
        // too (as an autoHeight header its labels): one read per column of
        // each row it lays out or the table's build updates (A1's bound:
        // the rows on screen re-read their cells), still O(visible) rows.
        expect(
          c.text,
          lessThanOrEqualTo(math.max(c.rowLayouts, c.rows) * _columnCount),
          reason: reason,
        );
        expect(c.rowLayouts, lessThanOrEqualTo(d.rowLayouts), reason: reason);
        // The MzTableRow, once per row laid out anew or updated (A5).
        expect(
          c.wrappers,
          lessThanOrEqualTo(math.max(c.rowLayouts, c.rows)),
          reason: reason,
        );
      }
      for (final action in ['sideways one column', 'mouse over the rows']) {
        expect(custom[action]!.cellBuilds, 0, reason: action);
        expect(custom[action]!.wrappers, 0, reason: action);
      }
      final rebuild = custom['parent rebuild']!;
      expect(rebuild.rowLayouts, 0);
      expect(rebuild.cellBuilds, lessThanOrEqualTo(rebuild.rows));
      expect(rebuild.wrappers, lessThanOrEqualTo(rebuild.rows));
      expect(custom['mount']!.rowLayouts, lessThan(visibleRows * 2));
    });

    testWidgets('the app rows are the table rows of the custom role', (
      tester,
    ) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await pumpBigTable(tester, _table(_Rows.groupCells, horizontal));
      final roles = {
        for (final row in tester.widgetList<RawMzTableRow>(
          find.byType(RawMzTableRow),
        ))
          row.role,
      };
      await unmount(tester);
      expect(roles, {MzTableRowRole.header, MzTableRowRole.custom});
    });

    testWidgets(
      'MzRowDecorationInset updateShouldNotify and MzTableRow.cells rebuild',
      (tester) async {
        final plan = MzColumnPlan(const [
          MzColumn(id: 'a', title: 'A', width: MzColumnWidth.fixed(100)),
        ]);
        String? cellText(MzColumn c) => 'x';
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MzRowDecorationInset(
              inset: const EdgeInsets.only(left: 4),
              child: MzTableRow.cells(plan: plan, cellText: cellText),
            ),
          ),
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MzRowDecorationInset(
              inset: const EdgeInsets.only(left: 8),
              child: MzTableRow.cells(plan: plan, cellText: cellText),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MzTableRow.cells callback equality/hashCode and systemFonts cache clear',
      (tester) async {
        final plan = MzColumnPlan([
          MzColumn(
            id: 'a',
            title: 'A',
            width: const MzColumnWidth.fixed(120),
            text: (i) => 'a$i',
          ),
        ]);
        String? cellText(MzColumn c) => 'val-${c.id}';
        var v = 0;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTableRow.cells(
                plan: plan,
                cellText: v == 0 ? cellText : (c) => 'other-${c.id}',
              );
            },
          ),
        );
        final first = tester.widget<RawMzTableRow>(find.byType(RawMzTableRow));
        expect(first.cellText.hashCode, first.cellText.hashCode);
        // Rebuild with identical callbacks hits _MzAppRowCells.== true.
        rebuild(() {});
        await tester.pump();
        final same = tester.widget<RawMzTableRow>(find.byType(RawMzTableRow));
        expect(same.cellText, first.cellText);
        // Rebuild with different callback hits _MzAppRowCells.== false.
        rebuild(() => v = 1);
        await tester.pump();
        final diff = tester.widget<RawMzTableRow>(find.byType(RawMzTableRow));
        expect(diff.cellText, isNot(first.cellText));
        // System font change clears the standalone row's text cache.
        await PaintingBinding.instance.handleSystemMessage(const {
          'type': 'fontsChange',
        });
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  });
}

String _text(int r) => 'r$r';

List<MzColumnNode> _columns() => [
  for (var c = 0; c < 6; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: const MzColumnWidth.fixed(120),
      pin: c == 0 ? MzColumnPin.leading : MzColumnPin.none,
      text: _text,
      cellBuilder: c == 2 ? (_, cell) => Text('w${cell.row}') : null,
    ),
];

// --- Helpers from mz_table_app_row_auto_height_test.dart ---
/// The theme's row height in these tests ([pumpTable]).
const double _row = 30;

/// A 60 px tall widget cell.
const double _tall = 60;

/// The app row among the table's rows.
Finder _appRow() => find.byWidgetPredicate(
  (w) => w is RawMzTableRow && w.role == MzTableRowRole.custom,
);

/// Columns a, b and c, resizable from 100 (min 50), and painted text;
/// c drives no data row's height (MzColumn.drivesHeight), which an app
/// row's own cells do not follow: each of them sizes the row.
List<MzColumnNode> _m1Columns() => [
  for (final id in ['a', 'b', 'c'])
    MzColumn(
      id: id,
      title: 'H$id',
      width: const MzColumnWidth.resizable(100, minExtent: 50),
      drivesHeight: id == 'c' ? false : null,
      text: (i) => '$id$i',
    ),
];

/// A wrapping text 80 px wide at 20 px per character (the test font): one
/// 20 px line in a cell 80 wide or more, two (40 px) in a narrower one.
Widget _note() =>
    const Text('a bb', key: ValueKey('note'), style: TextStyle(fontSize: 20));

/// The app's table: rows 0, 2 and 3 are data rows, row 1 its app row
/// [cells] makes; the app keeps its columns and applies each End.
class _App {
  _App(this.cells, {this.itemExtent, this.rowHandles = false});

  final Widget Function(BuildContext context) cells;
  final double? itemExtent;

  /// Whether rows move by their handles (MzRowPickup.handle), which puts
  /// the handle column first.
  final bool rowHandles;
  List<MzColumnNode> columns = _m1Columns();
  final resizes = <MzColumnResizeEvent>[];
  final moves = <MzColumnReorderEvent>[];
  final rowMoves = <MzRowReorderEnd>[];

  List<Object> get ids => [for (final c in mzLeavesOf(columns)) c.id];

  double widthOf(Object id) =>
      (mzLeavesOf(columns).firstWhere((c) => c.id == id).width
              as MzResizableColumnWidth)
          .initial;

  Widget build() => StatefulBuilder(
    builder: (context, setState) => MzTable(
      delegate: MzTableBuilderDelegate(
        rowCount: 4,
        rowKey: (i) => i,
        rowKindAt: (i) => i == 1 ? MzTableRowKind.custom : MzTableRowKind.row,
        specialRowBuilder: (context, index, kind) => cells(context),
      ),
      columns: columns,
      itemExtent: itemExtent,
      columnResizing: MzColumnResizing(
        onResize: (event) {
          resizes.add(event);
          if (event is MzColumnResizeEnd) {
            setState(() => columns = event.applyTo(columns));
          }
        },
      ),
      columnReordering: MzColumnReordering(
        onReorder: (event) {
          moves.add(event);
          if (event is MzColumnReorderEnd) {
            setState(() => columns = event.applyTo(columns));
          }
        },
      ),
      rowReordering: !rowHandles
          ? null
          : MzRowReordering(
              pickup: MzRowPickup.handle,
              canDrag: (index, kind) => true,
              displaceRows: false,
              onReorder: (event) {
                if (event is MzRowReorderEnd) rowMoves.add(event);
              },
            ),
    ),
  );
}

/// The app row of [context]'s table: [cellBuilder]'s widgets, growing to
/// them.
Widget _autoRow(
  BuildContext context, {
  Widget? Function(BuildContext context, MzColumn column)? cellBuilder,
  int Function(MzColumn column)? columnSpan,
}) => MzTableRow.cells(
  plan: MzSliverTable.planOf(context),
  autoHeight: true,
  cellText: (column) => null,
  cellBuilder: cellBuilder,
  columnSpan: columnSpan,
);

Future<_App> _pump(WidgetTester tester, _App app) async {
  await pumpTable(tester, app.build());
  return app;
}

/// The top of data row [index] on screen.
double _top(WidgetTester tester, int index) =>
    tester.getTopLeft(dataRow(index)).dy;

// --- Helpers from mz_table_app_row_cells_test.dart ---
const _people = [('Ann', 'Oslo', 31), ('Bob', 'Rome', 42), ('Cy', 'Lima', 23)];

/// Columns name, city and age, 100 wide (the legacy `personColumns`).
List<MzColumnNode> _personColumns() => [
  MzColumn(
    id: 'name',
    title: 'Name',
    width: const MzColumnWidth.fixed(100),
    text: (r) => _people[r].$1,
  ),
  MzColumn(
    id: 'city',
    title: 'City',
    width: const MzColumnWidth.fixed(100),
    text: (r) => _people[r].$2,
  ),
  MzColumn(
    id: 'age',
    title: 'Age',
    width: const MzColumnWidth.fixed(100),
    text: (r) => '${_people[r].$3}',
  ),
];

/// A table of [_people] whose row 1 is a custom row [build] makes.
Widget _customRowTable(
  Widget Function(BuildContext context) build, {
  List<MzColumnNode>? columns,
  double? itemExtent = 30,
  ScrollController? horizontal,
}) => MzTable(
  delegate: MzTableBuilderDelegate(
    rowCount: 3,
    rowKindAt: (i) => i == 1 ? MzTableRowKind.custom : MzTableRowKind.row,
    specialRowBuilder: (context, index, kind) => build(context),
  ),
  columns: columns ?? _personColumns(),
  itemExtent: itemExtent,
  horizontalDetails: horizontal == null
      ? null
      : ScrollableDetails.horizontal(controller: horizontal),
);

/// The app row among the table's rows.
Finder _m2AppRow() => find.byWidgetPredicate(
  (w) => w is RawMzTableRow && w.role == MzTableRowRole.custom,
);

/// The widget cells the app row mounts.
int _widgetCells(WidgetTester tester) {
  var count = 0;
  tester.element(_m2AppRow()).visitChildren((_) => count++);
  return count;
}

/// Wide columns: a leading pin, eight body columns and a trailing pin.
List<MzColumnNode> _wideColumns() => [
  MzColumn(
    id: 'lead',
    width: const MzColumnWidth.fixed(100),
    pin: MzColumnPin.leading,
    text: (r) => 'lead $r',
  ),
  for (var c = 0; c < 8; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(150),
      text: (r) => 'c$c r$r',
    ),
  MzColumn(
    id: 'tail',
    width: const MzColumnWidth.fixed(100),
    pin: MzColumnPin.trailing,
    text: (r) => 'tail $r',
  ),
];

// --- Helpers from mz_table_app_row_cost_test.dart ---
const _columnCount = 16;

/// Widget cells built so far.
int _cellBuilds = 0;

class _Cell extends StatelessWidget {
  const _Cell(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    _cellBuilds++;
    return Text(label);
  }
}

/// [_columnCount] columns of 150, the first pinned; column c3 a widget
/// column (its cell builder builds data rows' cells only).
List<MzColumnNode> _m3Columns() => [
  for (var c = 0; c < _columnCount; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(150),
      pin: c == 0 ? MzColumnPin.leading : MzColumnPin.none,
      text: (r) {
        Calls.text++;
        return 'r$r c$c';
      },
      cellBuilder: c == 3 ? (_, cell) => _Cell('w${cell.row}') : null,
    ),
];

/// The group of row [index]: every row is a group row.
MzTableGroup _groupAt(int index) => MzTableGroup(
  key: index,
  columnId: 'c0',
  value: index,
  depth: 0,
  count: 1,
  collapsed: false,
);

/// The app's group row: painted text in every column but c3, its widget.
Widget _groupRow(BuildContext context, int index, MzTableGroup group) =>
    MzTableRow.cells(
      plan: MzSliverTable.planOf(context),
      cellText: (column) {
        Calls.text++;
        return column.id == 'c3' ? null : 'g${group.value} ${column.id}';
      },
      cellBuilder: (context, column) => _Cell('g${group.value}'),
    );

/// The app's custom row that grows to its content
/// (`MzTableRow.cells(autoHeight: true)`): as [_groupRow]; the data rows
/// it is compared with grow to theirs too (their widget column drives
/// their height).
Widget _customRow(BuildContext context, int index, MzTableRowKind kind) =>
    MzTableRow.cells(
      plan: MzSliverTable.planOf(context),
      autoHeight: true,
      cellText: (column) {
        Calls.text++;
        return column.id == 'c3' ? null : 'a$index ${column.id}';
      },
      cellBuilder: (context, column) => _Cell('a$index'),
    );

enum _Rows { data, groupCells, customAuto }

final _dataRows = MzTableBuilderDelegate(
  rowCount: rowCountBig,
  rowKey: (i) => i,
  indexOfRowKey: (key) => key as int,
);

final _groupRows = MzTableBuilderDelegate(
  rowCount: rowCountBig,
  rowKey: (i) => i,
  indexOfRowKey: (key) => key as int,
  rowKindAt: (_) => const MzTableRowKind.group(level: 0),
  groupAt: _groupAt,
  groupRowOf: (_) => null,
);

final _customRows = MzTableBuilderDelegate(
  rowCount: rowCountBig,
  rowKey: (i) => i,
  indexOfRowKey: (key) => key as int,
  rowKindAt: (_) => MzTableRowKind.custom,
  specialRowBuilder: _customRow,
);

final List<MzColumnNode> _cols = _m3Columns();

const _grouping = MzTableGrouping(groupRowBuilder: _groupRow, pinned: false);

Widget _table(_Rows rows, ScrollController horizontal) => MzTable(
  delegate: switch (rows) {
    _Rows.data => _dataRows,
    _Rows.groupCells => _groupRows,
    _Rows.customAuto => _customRows,
  },
  columns: _cols,
  grouping: rows == _Rows.groupCells ? _grouping : null,
  horizontalDetails: ScrollableDetails.horizontal(controller: horizontal),
);

/// What one action cost.
typedef _Cost = ({
  int builds,
  int cellBuilds,
  int text,
  int rowLayouts,
  int wrappers,
  int rows,
});

const _actions = [
  'mount',
  'jump to the middle',
  'scroll 10 rows',
  'sideways one column',
  'parent rebuild',
  'mouse over the rows',
];

/// The cost of each of [_actions] on a table of [rows].
Future<Map<String, _Cost>> _measure(WidgetTester tester, _Rows rows) async {
  final horizontal = ScrollController();
  addTearDown(horizontal.dispose);
  final costs = <String, _Cost>{};
  Future<void> run(String name, Future<void> Function() action) async {
    _cellBuilds = 0;
    final p = Probe(tableRows);
    await p.record(() async {
      await action();
      await tester.pump();
    });
    final wrappers =
        (p.buildTypes['MzGroupRowSlot'] ?? 0) +
        (p.buildTypes['MzTableRow'] ?? 0);
    costs[name] = (
      builds: p.builds - wrappers,
      cellBuilds: _cellBuilds,
      text: p.text,
      rowLayouts: p.rowLayouts,
      wrappers: wrappers,
      // The rows on screen (the cache area too), all of which the table's
      // build updates (contract A5).
      rows: tester.widgetList(find.byType(RawMzTableRow)).length,
    );
  }

  late HostState host;
  await run('mount', () async {
    await pumpBigTable(
      tester,
      Host(
        builder: (context, h) {
          host = h;
          return _table(rows, horizontal);
        },
      ),
    );
  });
  final vertical = scrollOf(tester, Axis.vertical);
  await run('jump to the middle', () async {
    vertical.jumpTo(rowCountBig / 2 * rowH);
  });
  await run('scroll 10 rows', () async {
    vertical.jumpTo(vertical.pixels + 10 * rowH);
  });
  await run('sideways one column', () async {
    horizontal.jumpTo(150);
  });
  await run('parent rebuild', () async => host.update());
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: const Offset(400, 200));
  await tester.pump();
  await run('mouse over the rows', () async {
    for (var y = 200.0; y < 500; y += rowH) {
      await mouse.moveTo(Offset(400, y));
    }
  });
  await mouse.removePointer();
  await unmount(tester);
  return costs;
}
