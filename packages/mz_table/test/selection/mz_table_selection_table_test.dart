import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSliver;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_edge_auto_scroller.dart'
    show mzGlobalRectOf;
import 'package:mz_table/src/selection/mz_checkbox_column.dart'
    show MzCheckboxPainter;
import 'package:mz_table/src/table/mz_table_scope.dart';

import '../support/clipboard_harness.dart';
import '../support/feature_table.dart';
import '../support/selection_harness.dart';
import '../support/table_harness.dart';

/// A table whose row selection the test owns, as an app does.
class _RowsHarness extends StatefulWidget {
  const _RowsHarness({
    required this.log,
    this.initial = MzSelectedRows.none,
    this.checkboxColumn = false,
    this.mode = MzSelectionMode.multi,
    this.selectOnTap = MzRowClickSelect.desktop,
    this.selectAll = MzSelectAllScope.loaded,
    this.navigation,
    this.applies = true,
    this.shiftRange = false,
  });

  final List<MzSelectedRows> log;
  final MzSelectedRows initial;
  final bool checkboxColumn;
  final MzSelectionMode mode;
  final MzRowClickSelect? selectOnTap;
  final MzSelectAllScope selectAll;
  final MzTableNavigation? navigation;
  final bool shiftRange;

  /// Whether the app takes the asked selection (else it keeps its own).
  final bool applies;

  @override
  State<_RowsHarness> createState() => _RowsHarnessState();
}

class _RowsHarnessState extends State<_RowsHarness> {
  late MzSelectedRows selected = widget.initial;

  @override
  Widget build(BuildContext context) => MzTable.builder(
    rowCount: 10,
    rowKey: (i) => i,
    indexOfRowKey: (key) => key as int,
    columns: featureColumns(),
    itemExtent: featureRowHeight,
    navigation: widget.navigation,
    selection: MzTableSelection.rows(
      selected: selected,
      checkboxColumn: widget.checkboxColumn ? const MzCheckboxColumn() : null,
      checkboxShiftRange: widget.shiftRange,
      mode: widget.mode,
      selectOnTap: widget.selectOnTap,
      selectAll: widget.selectAll,
      onChanged: (change) {
        final rows = change.applyTo(selected);
        widget.log.add(rows);
        if (widget.applies) setState(() => selected = rows);
      },
    ),
  );
}

/// Whether row [index] tells screen readers it is selected.
bool _selectedSemantics(WidgetTester tester, int index) =>
    renderRow(tester, dataRow(index)).selected ?? false;

// 4 columns of 100 px, rows of 40 px under a 40 px header.
Offset _s1Cell(int row, int column) =>
    Offset(column * 100 + 50, 40 + row * 40 + 20);

Widget _s1Table(
  List<MzCellRangeChange> events,
  MzTableController controller, {
  bool merged = false,
}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      height: 400,
      child: MzTableTheme.merge(
        data: const MzTableThemeData(dataRowHeight: 40),
        child: MzTable.builder(
          rowCount: 8,
          rowKey: (i) => i,
          indexOfRowKey: (key) => key as int,
          itemExtent: 40,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          mergedCells: merged
              ? MzMergedCells(
                  columnSpan: (index, column) =>
                      column.id == 'b' && index == 2 ? 2 : 1,
                )
              : null,
          columns: [
            for (final id in ['a', 'b', 'c', 'd'])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(100),
                text: (i) => '$id$i',
              ),
          ],
          selection: MzTableSelection.cells(onRangeChanged: events.add),
        ),
      ),
    ),
  ),
);

Widget _s5Table({
  required ValueChanged<MzSelectedRows> rowsLog,
  required List<MzCellRangeChange> cellsLog,
  MzTableNavigation navigation = const MzTableNavigation.cells(),
}) {
  var selected = MzSelectedRows.none;
  return StatefulBuilder(
    builder: (context, setState) => MzTable.builder(
      rowCount: 10,
      rowKey: (i) => i,
      indexOfRowKey: (key) => key as int,
      columns: featureColumns(),
      itemExtent: featureRowHeight,
      navigation: navigation,
      selection: MzTableSelection.rows(
        selected: selected,
        onChanged: (change) {
          final rows = change.applyTo(selected);
          rowsLog(rows);
          setState(() => selected = rows);
        },
        cells: MzTableSelection.cells(onRangeChanged: cellsLog.add),
      ),
    ),
  );
}

void main() {
  group('mz_table_selection_table_test', () {
    group('rows', () {
      testWidgets('desktop: click, Ctrl+click and Shift+click', (tester) async {
        final log = <MzSelectedRows>[];
        await pumpTable(tester, _RowsHarness(log: log));
        await tapFeatureCell(tester, 2, 0);
        expect(log.last, const MzSelectedRows({2}));
        await withKeyHeld(
          tester,
          primaryModifier,
          () => tapFeatureCell(tester, 4, 0),
        );
        expect(log.last, const MzSelectedRows({2, 4}));
        await withKeyHeld(
          tester,
          primaryModifier,
          () => tapFeatureCell(tester, 2, 0),
        );
        expect(log.last, const MzSelectedRows({4}));
        // The anchor is the last clicked row (2), deselected or not.
        await withKeyHeld(
          tester,
          LogicalKeyboardKey.shiftLeft,
          () => tapFeatureCell(tester, 6, 1),
        );
        expect(log.last, const MzSelectedRows({2, 3, 4, 5, 6}));
        await withKeyHeld(
          tester,
          LogicalKeyboardKey.shiftLeft,
          () => tapFeatureCell(tester, 4, 1),
        );
        expect(log.last, const MzSelectedRows({2, 3, 4}));
        await tapFeatureCell(tester, 1, 0);
        expect(log.last, const MzSelectedRows({1}));
        expect(_selectedSemantics(tester, 1), isTrue);
        expect(_selectedSemantics(tester, 4), isFalse);
      }, variant: TargetPlatformVariant.desktop());

      testWidgets('toggle keeps other rows', (tester) async {
        final log = <MzSelectedRows>[];
        await pumpTable(
          tester,
          _RowsHarness(log: log, selectOnTap: MzRowClickSelect.toggle),
        );
        await tapFeatureCell(tester, 1, 0);
        await tester.pump(kDoubleTapTimeout);
        await tapFeatureCell(tester, 3, 0);
        await tester.pump(kDoubleTapTimeout);
        expect(log.last, const MzSelectedRows({1, 3}));
        await tapFeatureCell(tester, 1, 0);
        expect(log.last, const MzSelectedRows({3}));
      });

      testWidgets('replace selects only the clicked row', (tester) async {
        final log = <MzSelectedRows>[];
        await pumpTable(
          tester,
          _RowsHarness(log: log, selectOnTap: MzRowClickSelect.replace),
        );
        await tapFeatureCell(tester, 1, 0);
        await tapFeatureCell(tester, 3, 0);
        expect(log.last, const MzSelectedRows({3}));
      });

      testWidgets('without selectOnTap a click selects nothing', (
        tester,
      ) async {
        final log = <MzSelectedRows>[];
        await pumpTable(tester, _RowsHarness(log: log, selectOnTap: null));
        await tapFeatureCell(tester, 1, 0);
        expect(log, isEmpty);
      });

      testWidgets('single mode replaces, even with Ctrl', (tester) async {
        final log = <MzSelectedRows>[];
        await pumpTable(
          tester,
          _RowsHarness(log: log, mode: MzSelectionMode.single),
        );
        await tapFeatureCell(tester, 1, 0);
        await withKeyHeld(
          tester,
          primaryModifier,
          () => tapFeatureCell(tester, 3, 0),
        );
        expect(log.last, const MzSelectedRows({3}));
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      testWidgets('the table only reports: the app decides what shows', (
        tester,
      ) async {
        final log = <MzSelectedRows>[];
        await pumpTable(tester, _RowsHarness(log: log, applies: false));
        await tapFeatureCell(tester, 2, 0);
        expect(log.single, const MzSelectedRows({2}));
        expect(_selectedSemantics(tester, 2), isFalse);
      });

      testWidgets('the app selection shows on its rows', (tester) async {
        await pumpTable(
          tester,
          const _RowsHarness(log: [], initial: MzSelectedRows({3, 5})),
        );
        expect(_selectedSemantics(tester, 3), isTrue);
        expect(_selectedSemantics(tester, 5), isTrue);
        expect(_selectedSemantics(tester, 4), isFalse);
      });

      group('checkbox column', () {
        Offset checkbox(WidgetTester tester, int row) {
          final rect = tester.getRect(dataRow(row));
          return Offset(rect.left + 20, rect.center.dy);
        }

        Offset header(WidgetTester tester) {
          final first = tester.getRect(dataRow(0));
          return Offset(first.left + 20, first.top - 10);
        }

        testWidgets('the columns move over for it', (tester) async {
          final taps = <MzTableVicinity>[];
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 20,
              rowKey: (i) => i,
              columns: featureColumns(),
              itemExtent: featureRowHeight,
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                onChanged: (_) {},
                checkboxColumn: const MzCheckboxColumn(),
              ),
              gestures: MzTableGestures(
                onCellTap: (details) {
                  taps.add(details.cell!);
                  return .forwarded;
                },
              ),
            ),
          );
          // The checkbox column is 40 px wide: x 90 is still column 0.
          final rect = tester.getRect(dataRow(1));
          await tester.tapAt(Offset(rect.left + 90, rect.center.dy));
          await tester.pump(kDoubleTapTimeout);
          await tester.tapAt(Offset(rect.left + 150, rect.center.dy));
          await tester.pump(kDoubleTapTimeout);
          expect(taps, const [
            MzTableVicinity(row: 1, column: 0, rowKey: 1),
            MzTableVicinity(row: 1, column: 1, rowKey: 1),
          ]);
        });

        testWidgets("the checkbox column's settings make its column", (
          tester,
        ) async {
          final log = <MzSelectedRows>[];
          const style = MzCheckboxStyle(size: 22);
          await pumpTable(
            tester,
            StatefulBuilder(
              builder: (context, setState) => MzTable.builder(
                rowCount: 10,
                rowKey: (i) => i,
                columns: featureColumns(),
                itemExtent: featureRowHeight,
                selection: MzTableSelection.rows(
                  selected: log.lastOrNull ?? MzSelectedRows.none,
                  checkboxColumn: const MzCheckboxColumn(style: style),
                  selectOnTap: null,
                  onChanged: (change) => setState(
                    () => log.add(
                      change.applyTo(log.lastOrNull ?? MzSelectedRows.none),
                    ),
                  ),
                ),
              ),
            ),
          );
          final leaves = planOf(tester).leaves;
          expect(leaves.where((c) => c.id == 'select'), hasLength(1));
          // The header's box is drawn in the column's style.
          final painter = tester
              .widgetList<CustomPaint>(find.byType(CustomPaint))
              .map((paint) => paint.painter)
              .whereType<MzCheckboxPainter>()
              .single;
          expect(painter.style.size, style.size);
          await tester.tapAt(checkbox(tester, 2));
          await tester.pump(kDoubleTapTimeout);
          expect(log.last, const MzSelectedRows({2}));
          await tester.tapAt(header(tester));
          await tester.pump(kDoubleTapTimeout);
          expect(log.last.keys, {for (var i = 0; i < 10; i++) i});
        });

        testWidgets('the checkbox column goes at its index, with its id, '
            'width, pin and title', (tester) async {
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 10,
              rowKey: (i) => i,
              columns: featureColumns(),
              itemExtent: featureRowHeight,
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                onChanged: (_) {},
                checkboxColumn: const MzCheckboxColumn(
                  id: 'tick',
                  index: 1,
                  width: MzColumnWidth.fixed(52),
                  pin: MzColumnPin.none,
                  title: 'Pick',
                ),
              ),
            ),
          );
          final leaves = planOf(tester).leaves;
          final tick = leaves[1];
          expect(tick.id, 'tick');
          expect(tick.title, 'Pick');
          expect(tick.width, const MzColumnWidth.fixed(52));
          expect(tick.pin, MzColumnPin.none);
          expect(leaves.first.id, isNot('tick'));
          expect(leaves.where((c) => c.id == 'tick'), hasLength(1));
        });

        testWidgets('the header checkbox selects every row, then none', (
          tester,
        ) async {
          final log = <MzSelectedRows>[];
          await pumpTable(tester, _RowsHarness(log: log, checkboxColumn: true));
          await tester.tapAt(header(tester));
          await tester.pump(kDoubleTapTimeout);
          expect(log.last.keys, {for (var i = 0; i < 10; i++) i});
          expect(_selectedSemantics(tester, 7), isTrue);
          await tester.tapAt(header(tester));
          await tester.pump(kDoubleTapTimeout);
          expect(log.last, MzSelectedRows.none);
        });

        testWidgets('in all-rows mode the header selects all except none, '
            'and a checkbox excludes its row', (tester) async {
          final log = <MzSelectedRows>[];
          await pumpTable(
            tester,
            _RowsHarness(
              log: log,
              checkboxColumn: true,
              selectAll: MzSelectAllScope.all,
            ),
          );
          await tester.tapAt(header(tester));
          await tester.pump(kDoubleTapTimeout);
          expect(log.last, const MzSelectedRows.allExcept());
          expect(_selectedSemantics(tester, 7), isTrue);
          await tester.tapAt(checkbox(tester, 3));
          await tester.pump(kDoubleTapTimeout);
          expect(log.last, const MzSelectedRows.allExcept({3}));
          expect(_selectedSemantics(tester, 3), isFalse);
          expect(_selectedSemantics(tester, 4), isTrue);
        });

        // The rows the table does not show keep their selection.
        testWidgets('in all-rows mode the header of the loaded rows '
            'deselects them', (tester) async {
          final log = <MzSelectedRows>[];
          await pumpTable(
            tester,
            _RowsHarness(
              log: log,
              checkboxColumn: true,
              initial: const MzSelectedRows.allExcept(),
            ),
          );
          await tester.tapAt(header(tester));
          await tester.pump(kDoubleTapTimeout);
          expect(
            log.last,
            MzSelectedRows.allExcept({for (var i = 0; i < 10; i++) i}),
          );
          expect(_selectedSemantics(tester, 0), isFalse);
        });

        testWidgets('in all-rows mode Shift+click deselects the run', (
          tester,
        ) async {
          final log = <MzSelectedRows>[];
          await pumpTable(
            tester,
            _RowsHarness(
              log: log,
              checkboxColumn: true,
              shiftRange: true,
              selectAll: MzSelectAllScope.all,
              initial: const MzSelectedRows.allExcept(),
            ),
          );
          await tester.tapAt(checkbox(tester, 2));
          await tester.pump(kDoubleTapTimeout);
          expect(log.last, const MzSelectedRows.allExcept({2}));
          await withKeyHeld(
            tester,
            LogicalKeyboardKey.shiftLeft,
            () => tester.tapAt(checkbox(tester, 5)),
          );
          expect(log.last, const MzSelectedRows.allExcept({2, 3, 4, 5}));
        });

        // In all-rows mode each checkbox flip names its row, and the app's
        // rows change by it.
        testWidgets('in all-rows mode checkbox taps exclude and include rows', (
          tester,
        ) async {
          final log = <MzSelectedRows>[];
          await pumpTable(
            tester,
            _RowsHarness(
              log: log,
              checkboxColumn: true,
              selectAll: MzSelectAllScope.all,
              initial: const MzSelectedRows.allExcept({1}),
            ),
          );
          await tester.tapAt(checkbox(tester, 3));
          await tester.pump(kDoubleTapTimeout);
          expect(log.last, const MzSelectedRows.allExcept({1, 3}));
          await tester.tapAt(checkbox(tester, 1));
          await tester.pump(kDoubleTapTimeout);
          expect(log.last, const MzSelectedRows.allExcept({3}));
          await tester.tapAt(checkbox(tester, 3));
          await tester.pump(kDoubleTapTimeout);
          expect(log.last, const MzSelectedRows.allExcept());
        });
      });

      group('keys', () {
        testWidgets('Ctrl+A follows the scope', (tester) async {
          final log = <MzSelectedRows>[];
          await pumpTable(
            tester,
            _RowsHarness(
              log: log,
              selectAll: MzSelectAllScope.all,
              navigation: const MzTableNavigation.rows(),
            ),
          );
          await tapFeatureCell(tester, 2, 0);
          await withKeyHeld(
            tester,
            primaryModifier,
            () => tester.sendKeyEvent(LogicalKeyboardKey.keyA),
          );
          expect(log.last, const MzSelectedRows.allExcept());
        }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
      });
    });

    group('cells', () {
      Widget cellTable(
        List<MzCellRangeChange> log, {
        bool range = true,
        bool columns = false,
        MzTableNavigation? navigation = const MzTableNavigation.cells(),
      }) => MzTable.builder(
        rowCount: 20,
        columns: featureColumns(),
        itemExtent: featureRowHeight,
        navigation: navigation,
        selection: MzTableSelection.cells(
          range: range,
          columns: columns,
          onRangeChanged: log.add,
        ),
      );

      testWidgets('a click selects the cell', (tester) async {
        final log = <MzCellRangeChange>[];
        await pumpTable(tester, cellTable(log));
        await clickFeatureCell(tester, 2, 1);
        expect(log.last.ranges, const [MzCellRange(2, 1, 2, 1)]);
      });

      testWidgets('a touch selects its cell on the tap', (tester) async {
        final log = <MzCellRangeChange>[];
        await pumpTable(tester, cellTable(log, navigation: null));
        await tapFeatureCell(tester, 3, 2);
        expect(log.last.ranges, const [MzCellRange(3, 2, 3, 2)]);
      });

      // Range drags skip touch pointers.
      testWidgets('a finger drag scrolls the rows and selects no range', (
        tester,
      ) async {
        final log = <MzCellRangeChange>[];
        await pumpTable(tester, cellTable(log, navigation: null));
        final top = tester.getRect(dataRow(5)).top;
        // dragFrom's pointer is a finger.
        await tester.dragFrom(
          featureCellCenter(tester, 5, 1),
          const Offset(0, -90),
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(dataRow(5)).top, lessThan(top));
        expect(log, isEmpty);
      });

      testWidgets('a mouse drag selects a rectangle of cells', (tester) async {
        final log = <MzCellRangeChange>[];
        await pumpTable(tester, cellTable(log));
        final mouse = await tester.startGesture(
          featureCellCenter(tester, 1, 0),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await mouse.moveTo(featureCellCenter(tester, 2, 1));
        await tester.pump();
        await mouse.moveTo(featureCellCenter(tester, 3, 2));
        await tester.pump();
        await mouse.up();
        await tester.pump();
        expect(log.last.ranges, const [MzCellRange(1, 0, 3, 2)]);
      });

      testWidgets('Shift+click extends from the anchor; Ctrl+click adds', (
        tester,
      ) async {
        final log = <MzCellRangeChange>[];
        await pumpTable(tester, cellTable(log));
        await clickFeatureCell(tester, 1, 1);
        await withKeyHeld(
          tester,
          LogicalKeyboardKey.shiftLeft,
          () => clickFeatureCell(tester, 3, 2),
        );
        expect(log.last.ranges, const [MzCellRange(1, 1, 3, 2)]);
        await withKeyHeld(
          tester,
          primaryModifier,
          () => clickFeatureCell(tester, 6, 0),
        );
        expect(log.last.ranges, const [
          MzCellRange(1, 1, 3, 2),
          MzCellRange(6, 0, 6, 0),
        ]);
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      testWidgets('without range a drag selects one cell', (tester) async {
        final log = <MzCellRangeChange>[];
        await pumpTable(tester, cellTable(log, range: false));
        final mouse = await tester.startGesture(
          featureCellCenter(tester, 1, 0),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await mouse.moveTo(featureCellCenter(tester, 3, 2));
        await tester.pump();
        await mouse.up();
        await tester.pump();
        expect(
          log.last.ranges.single,
          anyOf(const MzCellRange(1, 0, 1, 0), const MzCellRange(3, 2, 3, 2)),
        );
      });

      testWidgets('Shift+arrows extend the range; an arrow collapses it', (
        tester,
      ) async {
        final log = <MzCellRangeChange>[];
        await pumpTable(tester, cellTable(log));
        await clickFeatureCell(tester, 2, 1);
        await withKeyHeld(tester, LogicalKeyboardKey.shiftLeft, () async {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        });
        expect(log.last.ranges, const [MzCellRange(2, 1, 3, 2)]);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(log.last.ranges, const [MzCellRange(4, 2, 4, 2)]);
      });

      testWidgets('Ctrl+A selects every cell as one range', (tester) async {
        final log = <MzCellRangeChange>[];
        await pumpTable(tester, cellTable(log));
        await clickFeatureCell(tester, 2, 1);
        await withKeyHeld(
          tester,
          primaryModifier,
          () => tester.sendKeyEvent(LogicalKeyboardKey.keyA),
        );
        expect(log.last.ranges, const [MzCellRange(0, 0, 19, 3)]);
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      testWidgets('with columns, Ctrl+Space selects the focused column', (
        tester,
      ) async {
        final log = <MzCellRangeChange>[];
        await pumpTable(tester, cellTable(log, columns: true));
        await clickFeatureCell(tester, 2, 1);
        await withKeyHeld(
          tester,
          primaryModifier,
          () => tester.sendKeyEvent(LogicalKeyboardKey.space),
        );
        expect(log.last.columns, {1});
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      group('a right click', () {
        // Rewritten to the new contract (lead ruling after st5c, for
        // Pankaj's review): a right click is no press, so outside the range
        // it selects nothing and the range stays (legacy selected the
        // clicked cell).
        testWidgets('outside the range keeps it', (tester) async {
          final log = <MzCellRangeChange>[];
          await pumpTable(tester, cellTable(log));
          await clickFeatureCell(tester, 1, 0);
          await withKeyHeld(
            tester,
            LogicalKeyboardKey.shiftLeft,
            () => clickFeatureCell(tester, 2, 1),
          );
          final count = log.length;
          await clickFeatureCell(tester, 5, 2, buttons: kSecondaryButton);
          expect(log.length, count);
          expect(log.last.ranges, const [MzCellRange(1, 0, 2, 1)]);
        });

        testWidgets('inside the range keeps it', (tester) async {
          final log = <MzCellRangeChange>[];
          await pumpTable(tester, cellTable(log));
          await clickFeatureCell(tester, 1, 0);
          await withKeyHeld(
            tester,
            LogicalKeyboardKey.shiftLeft,
            () => clickFeatureCell(tester, 3, 2),
          );
          final count = log.length;
          await clickFeatureCell(tester, 2, 1, buttons: kSecondaryButton);
          expect(log.length, count);
          expect(log.last.ranges, const [MzCellRange(1, 0, 3, 2)]);
        });
      });

      testWidgets('a selection setting removed takes its marks away', (
        tester,
      ) async {
        final log = <MzCellRangeChange>[];
        await pumpTable(tester, cellTable(log));
        await clickFeatureCell(tester, 2, 1);
        expect(renderRow(tester, dataRow(2)).debugSelectedCells, {1});
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 20,
            columns: featureColumns(),
            itemExtent: featureRowHeight,
          ),
        );
        expect(renderRow(tester, dataRow(2)).debugSelectedCells, isEmpty);
      });
    });

    testWidgets('selected columns and cells selected one by one are '
        'outlined, not only tinted', (tester) async {
      MzColumn column(String id) => MzColumn(
        id: id,
        title: id.toUpperCase(),
        width: const MzColumnWidth.fixed(100),
        text: (i) => '$id$i',
      );
      final columns = [column('a'), column('b'), column('c')];
      final controller = MzTableController();
      addTearDown(controller.dispose);
      Future<void> pump(MzTableSelection selection) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: MzTable.builder(
                columns: columns,
                rowCount: 3,
                rowKey: (i) => i,
                indexOfRowKey: (key) => key as int,
                controller: controller,
                selection: selection,
              ),
            ),
          ),
        ),
      );
      await pump(const MzTableSelection.columns());
      Map<Object, ({bool top, bool bottom, bool left, bool right})> outlinesOf(
        int row,
      ) => renderRow(tester, dataRow(row)).debugRangeEdges;

      // b and c selected: one outline around both, top to bottom.
      controller.range.setRanges(const [
        MzCellRange.column('b'),
        MzCellRange.column('c'),
      ]);
      await tester.pump();
      for (final row in [0, 1, 2]) {
        final outlines = outlinesOf(row);
        expect(outlines.keys, {'b', 'c'});
        expect(outlines['b'], (
          top: row == 0,
          bottom: row == 2,
          left: true,
          right: false,
        ));
        expect(outlines['c'], (
          top: row == 0,
          bottom: row == 2,
          left: false,
          right: true,
        ));
      }
      controller.range.clear();
      await pump(const MzTableSelection.cells());
      controller.range.startRange(1, 'a');
      await tester.pump();
      expect(outlinesOf(0), isEmpty);
      expect(outlinesOf(1), {
        'a': (top: true, bottom: true, left: true, right: true),
      });
    });

    // A move the app applies rebuilds no row, so the rows read the range
    // again as they take the new order (the range spans columns by place,
    // from its start column to its end column).
    testWidgets('a range shows over the columns as the app moved them', (
      tester,
    ) async {
      MzColumn column(String id) => MzColumn(
        id: id,
        title: id.toUpperCase(),
        width: const MzColumnWidth.fixed(100),
        text: (i) => '$id$i',
      );
      final a = column('a');
      final b = column('b');
      final c = column('c');
      final controller = MzTableController();
      addTearDown(controller.dispose);
      Future<void> pump(List<MzColumnNode> columns) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: MzTable.builder(
                columns: columns,
                rowCount: 3,
                rowKey: (i) => i,
                indexOfRowKey: (key) => key as int,
                controller: controller,
                selection: const MzTableSelection.cells(),
              ),
            ),
          ),
        ),
      );
      await pump([a, b, c]);
      controller.range.setRange(const MzCellRange(1, 'a', 1, 'b'));
      await tester.pump();
      Set<Object> shown() => renderRow(tester, dataRow(1)).debugSelectedCells;

      expect(shown(), {'a', 'b'});
      await pump([a, c, b]);
      expect(shown(), {'a', 'b'});
    });
  });
  group('mz_table_selection_range_events_test', () {
    late List<MzCellRangeChange> events;
    late MzTableController controller;
    setUp(() {
      events = [];
      controller = MzTableController();
    });
    tearDown(() => controller.dispose());

    testWidgets('Shift+arrow and Ctrl+A report the keyboard', (tester) async {
      await tester.pumpWidget(_s1Table(events, controller));
      await tester.tapAt(_s1Cell(0, 0));
      await tester.pump(const Duration(milliseconds: 500));
      events.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(events.last.cause, SelectionChangedCause.keyboard);
      expect(events.last.range, const MzCellRange(0, 'a', 1, 'a'));
      events.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(events.single.cause, SelectionChangedCause.keyboard);
      expect(events.last.range, const MzCellRange(0, 'a', 7, 'd'));
    });

    testWidgets('the range comes widened over merged cells', (tester) async {
      await tester.pumpWidget(_s1Table(events, controller, merged: true));
      final gesture = await tester.startGesture(
        _s1Cell(2, 2),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.up();
      await tester.pump();
      // Row 2's b spans b and c: a press on c is on the merged cell.
      final change = events.last;
      expect(change.widened.last.anchorColumn, 'b');
      expect(change.widened.last.focusColumn, 'c');
    });

    testWidgets('a range the app sets is never reported', (tester) async {
      await tester.pumpWidget(_s1Table(events, controller));
      controller.range.setRange(const MzCellRange(1, 'a', 2, 'b'));
      await tester.pump();
      controller.range.clear();
      await tester.pump();
      expect(events, isEmpty);
    });
  });
  group('mz_table_selection_range_pointer_test', () {
    late MzTableController controller;
    late List<MzCellFill> fills;
    late List<MzColumnResizeEvent> resizes;

    setUp(() {
      controller = MzTableController();
      fills = [];
      resizes = [];
    });
    tearDown(() => controller.dispose());

    List<MzColumn> columns({bool resizable = false, bool pinD = false}) => [
      for (final id in ['a', 'b', 'c', 'd'])
        MzColumn(
          id: id,
          title: id.toUpperCase(),
          width: resizable
              ? const MzColumnWidth.resizable(100)
              : const MzColumnWidth.fixed(100),
          pin: pinD && id == 'd' ? MzColumnPin.leading : MzColumnPin.none,
          text: (i) => '$id$i',
        ),
    ];

    /// b and c merged ([merged]: in every row, or in [mergedRow] only).
    Future<void> pump(
      WidgetTester tester, {
      bool merged = false,
      int? mergedRow,
      bool range = true,
      bool resizable = false,
      bool pinD = false,
    }) async {
      await pumpTable(
        tester,
        MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: 20,
            rowKey: (i) => i,
            indexOfRowKey: (key) => key as int,
          ),
          columns: columns(resizable: resizable, pinD: pinD),
          controller: controller,
          itemExtent: 40,
          navigation: const MzTableNavigation.cells(),
          mergedCells: merged
              ? MzMergedCells(
                  columnSpan: (index, column) =>
                      column.id == 'b' &&
                          (mergedRow == null || index == mergedRow)
                      ? 2
                      : 1,
                )
              : null,
          columnResizing: resizable
              ? MzColumnResizing(onResize: resizes.add)
              : null,
          editing: MzTableEditing(onEdit: (_) {}, onFill: fills.add),
          selection: MzTableSelection.cells(range: range),
        ),
        size: const Size(400, 400),
      );
      await tester.pump();
    }

    /// The ranges as the table shows them (widened over merged cells).
    List<MzCellRange> shown(WidgetTester tester) =>
        MzTableScope.of(tester.element(dataRow(0))).cursorMarks!.shownRanges;

    /// The middle of [column]'s cell in data row [row], from the header's
    /// place of the column (a merged cell covers c).
    Offset cell(WidgetTester tester, int row, String column) => Offset(
      cellRect(tester, headerRow(), column)!.center.dx,
      tester.getCenter(dataRow(row)).dy,
    );

    Future<void> mouseDrag(WidgetTester tester, Offset from, Offset to) async {
      final g = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
      await g.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump();
      await g.moveTo(to);
      await tester.pump();
      await g.up();
      await tester.pump();
      await tester.pump(kDoubleTapTimeout);
    }

    /// The fill handle: the bottom trailing corner of [column]'s cell in
    /// data row [row].
    Offset handle(WidgetTester tester, int row, String column) =>
        cellRect(tester, dataRow(row), column)!.bottomRight -
        const Offset(2, 2);

    group('over merged cells (b and c merged)', () {
      testWidgets('a drag takes a merged cell whole at either end', (
        tester,
      ) async {
        await pump(tester, merged: true);
        // From a, into b's half: the range reaches c.
        await mouseDrag(tester, cell(tester, 1, 'a'), cell(tester, 3, 'b'));
        expect(shown(tester), [const MzCellRange(1, 'a', 3, 'c')]);
        // From d, into c's half: the range reaches b.
        await mouseDrag(tester, cell(tester, 1, 'd'), cell(tester, 3, 'c'));
        expect(shown(tester), [const MzCellRange(1, 'd', 3, 'b')]);
        // From the merged cell down its own column: both its columns.
        await mouseDrag(tester, cell(tester, 1, 'c'), cell(tester, 4, 'b'));
        expect(shown(tester).single.rows, (1, 4));
        expect(
          {shown(tester).single.anchorColumn, shown(tester).single.focusColumn},
          {'b', 'c'},
        );
      });

      testWidgets('a Shift-click on it extends the range over all of it', (
        tester,
      ) async {
        await pump(tester, merged: true);
        await mouseDrag(tester, cell(tester, 1, 'a'), cell(tester, 1, 'a'));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await mouseDrag(tester, cell(tester, 2, 'b'), cell(tester, 2, 'b'));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(shown(tester), [const MzCellRange(1, 'a', 2, 'c')]);
      });

      testWidgets('a touch tap on it selects it whole', (tester) async {
        await pump(tester, merged: true);
        await tester.tapAt(cell(tester, 2, 'c'));
        await tester.pump(kDoubleTapTimeout);
        expect(shown(tester), [const MzCellRange(2, 'b', 2, 'c')]);
      });

      testWidgets('a single-cell selection takes it whole too', (tester) async {
        await pump(tester, merged: true, range: false);
        await mouseDrag(tester, cell(tester, 3, 'c'), cell(tester, 3, 'c'));
        expect(shown(tester), [const MzCellRange(3, 'b', 3, 'c')]);
      });

      testWidgets('a merged cell inside the range, not at an end, widens its '
          'row; dragging back gives the columns back', (tester) async {
        // Only row 2 merges b and c.
        await pump(tester, merged: true, mergedRow: 2);
        final g = await tester.startGesture(
          cell(tester, 1, 'b'),
          kind: PointerDeviceKind.mouse,
        );
        await g.moveTo(cell(tester, 2, 'b'));
        await tester.pump();
        await g.moveTo(cell(tester, 3, 'b'));
        await tester.pump();
        // Row 2 shows its merged cell whole (the lead's ruling: a merged
        // cell inside the range widens its own row only).
        expect(
          renderRow(tester, dataRow(2)).debugSelectedCells,
          containsAll(<Object>['b']),
        );
        await g.moveTo(cell(tester, 1, 'b'));
        await tester.pump();
        await g.up();
        await tester.pump();
        expect(shown(tester), [const MzCellRange(1, 'b', 1, 'b')]);
        await tester.pump(kDoubleTapTimeout);
      });
    });

    group('on resizable columns', () {
      testWidgets('the fill handle is dragged, not the column edge under it', (
        tester,
      ) async {
        await pump(tester, resizable: true);
        await mouseDrag(tester, cell(tester, 1, 'b'), cell(tester, 2, 'b'));
        await mouseDrag(tester, handle(tester, 2, 'b'), cell(tester, 4, 'b'));
        expect(
          [for (final f in fills) (f.source, f.target)],
          const [(MzCellRange(1, 'b', 2, 'b'), MzCellRange(1, 'b', 4, 'b'))],
        );
        expect(resizes, isEmpty);
      });

      testWidgets('away from the fill handle the column edge still resizes', (
        tester,
      ) async {
        await pump(tester, resizable: true);
        await mouseDrag(tester, cell(tester, 1, 'b'), cell(tester, 2, 'b'));
        // On b's trailing edge two rows below the handle.
        final edge = Offset(handle(tester, 2, 'b').dx, cell(tester, 4, 'b').dy);
        await mouseDrag(tester, edge, edge + const Offset(40, 0));
        expect(fills, isEmpty);
        expect(resizes.whereType<MzColumnResizeEnd>(), isNotEmpty);
      });

      testWidgets('the fill handle shows its crosshair, the edge below it '
          'the resize cursor', (tester) async {
        await pump(tester, resizable: true);
        // One mouse makes the range, then hovers.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: cell(tester, 1, 'b'));
        await mouse.down(cell(tester, 1, 'b'));
        await mouse.moveTo(cell(tester, 2, 'b'));
        await tester.pump();
        await mouse.up();
        await tester.pump(kDoubleTapTimeout);
        expect(shown(tester), [const MzCellRange(1, 'b', 2, 'b')]);
        MouseCursor? cursor() =>
            RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
        await mouse.moveTo(handle(tester, 2, 'b'));
        await tester.pump();
        expect(cursor(), SystemMouseCursors.precise);
        await mouse.moveTo(
          Offset(handle(tester, 2, 'b').dx, cell(tester, 4, 'b').dy),
        );
        await tester.pump();
        // The resize zone's cursor (`SystemMouseCursors.resizeColumn`).
        expect(cursor(), SystemMouseCursors.resizeColumn);
      });
    });

    group('with a leading pin (display order d, a, b, c)', () {
      testWidgets('a drag covers the columns between on screen', (
        tester,
      ) async {
        await pump(tester, pinD: true);
        // d shows first, then a.
        expect(cell(tester, 1, 'd').dx, lessThan(cell(tester, 1, 'a').dx));
        await mouseDrag(tester, cell(tester, 1, 'd'), cell(tester, 2, 'a'));
        expect(shown(tester), [const MzCellRange(1, 'd', 2, 'a')]);
        final selected = renderRow(tester, dataRow(1)).debugSelectedCells;
        expect(selected, containsAll(<Object>['d', 'a']));
        expect(selected, isNot(contains('b')));
      });

      testWidgets('the fill handle sits on the right-most column on screen', (
        tester,
      ) async {
        await pump(tester, pinD: true);
        await mouseDrag(tester, cell(tester, 1, 'd'), cell(tester, 1, 'a'));
        await mouseDrag(tester, handle(tester, 1, 'a'), cell(tester, 3, 'a'));
        expect(
          [for (final f in fills) (f.source, f.target)],
          const [(MzCellRange(1, 'd', 1, 'a'), MzCellRange(1, 'd', 3, 'a'))],
        );
      });
    });

    testWidgets('dragging onto a covered column of a merged cell resolves '
        'focusColumn to the merged cell start', (tester) async {
      await pump(tester, merged: true);
      // Drag from row 1 col 'a' onto row 2 col 'c' (covered by merged 'b').
      await mouseDrag(tester, cell(tester, 1, 'a'), cell(tester, 2, 'c'));
      expect(controller.range.range?.focusColumn, 'b');
      expect(shown(tester), [const MzCellRange(1, 'a', 2, 'c')]);
    });

    testWidgets(
      'fill handle on data row 0 does not trigger crosshair cursor on '
      'the header row',
      (tester) async {
        await pump(tester, resizable: true);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: cell(tester, 0, 'b'));
        await mouse.down(cell(tester, 0, 'b'));
        await mouse.up();
        await tester.pump(kDoubleTapTimeout);
        final h = handle(tester, 0, 'b');
        final header = tester.getRect(headerRow());
        // Move to the bottom-right corner of header cell 'b' (same index 0!).
        await mouse.moveTo(Offset(h.dx, header.bottom - 2));
        await tester.pump();
        expect(
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
          isNot(SystemMouseCursors.precise),
        );
      },
    );
  });
  group('mz_table_selection_range_rows_test', () {
    late TestClipboard clipboard;
    late MzTableController controller;
    late StateSetter rebuild;
    late List<int> items;
    late List<String> order;
    late Set<String> hidden;
    var keyReads = 0;

    setUp(() {
      items = List.generate(10, (i) => i);
      order = ['a', 'b', 'c'];
      hidden = {};
      keyReads = 0;
      controller = MzTableController();
    });
    tearDown(() => controller.dispose());

    Future<void> pump(
      WidgetTester tester, {
      bool barFirst = false,
      bool readerFirst = false,
    }) async {
      clipboard = TestClipboard()..install(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    final shown = items;
                    final delegate = MzTableBuilderDelegate(
                      rowCount: shown.length,
                      rowKey: (i) {
                        keyReads++;
                        return shown[i];
                      },
                    );
                    final bar = MzTableStatusBar(
                      controller: controller,
                      delegate: delegate,
                      items: [
                        MzStatusItem.range(
                          aggregates: (range) => {
                            MzRangeAggregate.count:
                                range.rows.$2 - range.rows.$1 + 1,
                          },
                        ),
                      ],
                    );
                    final table = MzTableTheme.merge(
                      data: const MzTableThemeData(dataRowHeight: 30),
                      child: MzTable(
                        controller: controller,
                        delegate: delegate,
                        columns: [
                          for (final id in order)
                            MzColumn(
                              id: id,
                              width: const MzColumnWidth.fixed(90),
                              hidden: hidden.contains(id),
                              text: (i) => '$id${shown[i]}',
                            ),
                        ],
                        navigation: const MzTableNavigation.cells(),
                        selection: const MzTableSelection.cells(),
                        clipboard: const MzTableClipboard(),
                      ),
                    );
                    // An app's own widget above the table that shows the
                    // active range over the rows it gives the table.
                    final reader = ListenableBuilder(
                      listenable: controller.range,
                      builder: (context, _) => Text(
                        '${controller.range.range?.clampTo(shown.length)}',
                        key: const ValueKey('reader'),
                      ),
                    );
                    return Column(
                      children: [
                        if (readerFirst) reader,
                        if (barFirst) bar,
                        Expanded(child: table),
                        if (!barFirst) bar,
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      controller.cursor.focusCell(1, 'b');
      tester
          .widget<Focus>(
            find.byWidgetPredicate(
              (w) => w is Focus && w.focusNode?.debugLabel == 'MzTable',
            ),
          )
          .focusNode!
          .requestFocus();
      await tester.pump();
    }

    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool shift = false,
      bool control = false,
    }) async {
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      if (control) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      }
      await tester.sendKeyEvent(key);
      if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
    }

    Future<void> setItems(WidgetTester tester, List<int> next) async {
      rebuild(() => items = next);
      await tester.pumpAndSettle();
    }

    Future<void> setColumns(
      WidgetTester tester, {
      List<String>? to,
      Set<String>? hide,
    }) async {
      rebuild(() {
        order = to ?? order;
        hidden = hide ?? hidden;
      });
      await tester.pumpAndSettle();
    }

    Future<String?> copy(WidgetTester tester) async {
      clipboard.text = null;
      await press(tester, LogicalKeyboardKey.keyC, control: true);
      return clipboard.text;
    }

    Future<int> copiedRows(WidgetTester tester) async =>
        (await copy(tester))!.split('\n').length;

    String bar(WidgetTester tester) => tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(MzTableStatusBar),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data)
        .join(' ');

    const down = LogicalKeyboardKey.arrowDown;
    const keyA = LogicalKeyboardKey.keyA;

    testWidgets('control: the range copies its two cells', (tester) async {
      await pump(tester);
      await press(tester, down, shift: true);
      expect(await copy(tester), 'b1\nb2');
    });

    testWidgets('one of its end rows moved away leaves the anchor cell', (
      tester,
    ) async {
      await pump(tester);
      await press(tester, down, shift: true);
      await setItems(tester, [0, 1, 3, 4, 5, 6, 7, 8, 2, 9]);
      expect(controller.range.ranges, [const MzCellRange(1, 'b', 1, 'b')]);
      expect(await copy(tester), 'b1');
    });

    testWidgets("the app's sort leaves the anchor cell, where the cursor "
        'goes', (tester) async {
      await pump(tester);
      await press(tester, down, shift: true);
      await press(tester, LogicalKeyboardKey.arrowRight, shift: true);
      await setItems(tester, [for (var i = 9; i >= 0; i--) i]);
      expect(controller.range.ranges, [const MzCellRange(8, 'b', 8, 'b')]);
      expect(controller.cursor.value?.row, 8);
      expect(await copy(tester), 'b1');
    });

    testWidgets('a sort that puts another row between its end rows leaves '
        'the anchor cell', (tester) async {
      await pump(tester);
      controller.cursor.focusCell(2, 'b');
      await press(tester, down, shift: true);
      await press(tester, down, shift: true);
      expect(await copy(tester), 'b2\nb3\nb4');
      await setItems(tester, [2, 7, 4, 0, 1, 3, 5, 6, 8, 9]);
      expect(controller.range.ranges, [const MzCellRange(0, 'b', 0, 'b')]);
      expect(await copy(tester), 'b2');
    });

    testWidgets('a row inserted inside it does not join it', (tester) async {
      await pump(tester);
      await press(tester, down, shift: true);
      await setItems(tester, [0, 1, 42, 2, 3, 4, 5, 6, 7, 8, 9]);
      expect(await copy(tester), 'b1');
    });

    testWidgets('rows inserted above it, or updated in place, leave it at '
        'its rows', (tester) async {
      await pump(tester);
      await press(tester, down, shift: true);
      await setItems(tester, [40, 41, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
      expect(await copy(tester), 'b1\nb2');
      rebuild(() {});
      await tester.pumpAndSettle();
      expect(await copy(tester), 'b1\nb2');
      await setItems(tester, [41, 0, 1, 2, 3]);
      expect(await copy(tester), 'b1\nb2');
    });

    testWidgets('with its rows filtered out it takes no other row; its anchor '
        'cell comes back with its row', (tester) async {
      await pump(tester);
      await press(tester, down, shift: true);
      await setItems(tester, [0, 3]);
      expect(controller.range.isEmpty, isFalse);
      expect(controller.range.range?.clampTo(2), isNull);
      expect(await copy(tester), isNull);
      await setItems(tester, [0, 1, 3, 4, 5]);
      expect(await copy(tester), 'b1');
      // The keys go on from it.
      await press(tester, down, shift: true);
      expect(await copy(tester), 'b1\nb3');
    });

    testWidgets('a range whose column is hidden stays, and shows again with '
        'the column', (tester) async {
      await pump(tester);
      controller.cursor.focusCell(1, 'a');
      controller.range.setRange(const MzCellRange(1, 'b', 2, 'b'));
      await setColumns(tester, hide: {'b'});
      expect(controller.range.ranges, [const MzCellRange(1, 'b', 2, 'b')]);
      expect(await copy(tester), isNull, reason: 'none of it shows');
      await setColumns(tester, hide: {});
      expect(await copy(tester), 'b1\nb2');
      await setColumns(tester, hide: {'b'});
      await setItems(tester, [1, 0, 3, 4, 5, 2]);
      await setColumns(tester, hide: {});
      expect(controller.range.ranges, [const MzCellRange(0, 'b', 0, 'b')]);
      expect(await copy(tester), 'b1');
    });

    testWidgets('a column moved into it does not expand selection over '
        'unselected columns', (tester) async {
      await pump(tester);
      controller.cursor.focusCell(1, 'a');
      await press(tester, LogicalKeyboardKey.arrowRight, shift: true);
      expect(await copy(tester), 'a1\tb1');
      await setColumns(tester, to: ['a', 'c', 'b']);
      expect(controller.range.ranges, const [
        MzCellRange(1, 'a', 1, 'a'),
        MzCellRange(1, 'b', 1, 'b'),
      ]);
      expect(await copy(tester), isNot(contains('c1')));
    });

    testWidgets('Ctrl+A keeps every row through a new order', (tester) async {
      await pump(tester);
      await press(tester, keyA, control: true);
      await setItems(tester, [9, 8, 7, 6, 5, 4, 3, 2, 1, 0]);
      expect(await copiedRows(tester), 10);
      await setItems(tester, [9, 3, 2, 1]);
      expect(
        await copy(tester),
        'a9\tb9\tc9\na3\tb3\tc3\na2\tb2\tc2\na1\tb1\tc1',
      );
    });

    testWidgets('Ctrl+A takes the rows a page appends or prepends; a range '
        'over some rows keeps them', (tester) async {
      await pump(tester);
      await press(tester, keyA, control: true);
      await setItems(tester, [for (var i = 0; i < 15; i++) i]);
      expect(await copiedRows(tester), 15);
      await setItems(tester, [-1, for (var i = 0; i < 15; i++) i]);
      expect(await copiedRows(tester), 16);
      await press(tester, down);
      await press(tester, down, shift: true);
      final ranges = controller.range.ranges.toList();
      await setItems(tester, [-1, for (var i = 0; i < 20; i++) i]);
      expect(controller.range.ranges, ranges);
    });

    testWidgets('a range the user made over every row keeps its rows when '
        'a page appends or prepends rows', (tester) async {
      await pump(tester);
      controller.cursor.focusCell(0, 'a');
      await tester.pump();
      await press(tester, LogicalKeyboardKey.end, shift: true, control: true);
      final ranges = controller.range.ranges.toList();
      expect(ranges.single, const MzCellRange(0, 'a', 9, 'c'));
      await setItems(tester, [for (var i = 0; i < 15; i++) i]);
      expect(controller.range.ranges, ranges);
      expect(await copiedRows(tester), 10);
      await setItems(tester, [-1, for (var i = 0; i < 15; i++) i]);
      expect(controller.range.ranges, [const MzCellRange(1, 'a', 10, 'c')]);
      expect(await copiedRows(tester), 10);
      // Ctrl+A over it selects all: it takes the next page.
      await press(tester, keyA, control: true);
      await setItems(tester, [-1, for (var i = 0; i < 20; i++) i]);
      expect(await copiedRows(tester), 21);
    });

    testWidgets('Ctrl+A keeps taking new pages after a sort', (tester) async {
      await pump(tester);
      await press(tester, keyA, control: true);
      await setItems(tester, [for (var i = 9; i >= 0; i--) i]);
      expect(await copiedRows(tester), 10);
      await setItems(tester, [for (var i = 0; i < 15; i++) i]);
      expect(await copiedRows(tester), 15);
    });

    for (final barFirst in [false, true]) {
      testWidgets('a status bar ${barFirst ? 'above' : 'below'} the table '
          'shows the range that followed its rows, told after the build', (
        tester,
      ) async {
        await pump(tester, barFirst: barFirst);
        await press(tester, down, shift: true);
        await press(tester, down, shift: true);
        expect(bar(tester), contains('Count: 3'));
        var told = 0;
        controller.range.addListener(() => told++);
        Future<void> frame(List<int> next) async {
          rebuild(() => items = next);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await frame([40, for (var i = 0; i < 10; i++) i]);
        expect(bar(tester), contains('Count: 3'));
        expect(controller.range.ranges, [const MzCellRange(2, 'b', 4, 'b')]);
        expect(told, 1);
        await frame([for (var i = 9; i >= 0; i--) i]);
        expect(bar(tester), contains('Count: 1'));
        expect(told, 2);
        await frame([0, 1, 3]);
        expect(controller.range.ranges, [const MzCellRange(1, 'b', 1, 'b')]);
        expect(told, 3);
        await frame([0, 1, 3, 4, 5]);
        expect(told, 3);
        expect(await copy(tester), 'b1');
      });
    }

    testWidgets("an app's widget above the table reads the range its rows "
        'show in the frame after they come', (tester) async {
      await pump(tester, readerFirst: true);
      String reader() =>
          tester.widget<Text>(find.byKey(const ValueKey('reader'))).data!;
      await press(tester, down, shift: true);
      await press(tester, down, shift: true);
      expect(reader(), const MzCellRange(1, 'b', 3, 'b').toString());
      var told = 0;
      controller.range.addListener(() => told++);
      rebuild(() => items = [0, 1, 3]);
      await tester.pump();
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(reader(), const MzCellRange(1, 'b', 1, 'b').toString());
      expect(told, 1);
    });

    testWidgets('reading the ranges again costs no row key read', (
      tester,
    ) async {
      await pump(tester);
      await press(tester, down, shift: true);
      await setItems(tester, [0, 1, 3, 4, 5, 6, 7, 8, 2, 9]);
      final ranges = controller.range.ranges.toList();
      keyReads = 0;
      for (var i = 0; i < 100; i++) {
        expect(controller.range.ranges, ranges);
      }
      await tester.pump();
      expect(keyReads, 0);
    });
  });
  group('mz_table_selection_range_clipboard_test', () {
    late TestClipboard clipboard;
    late MzTableController controller;
    late List<MzCellPaste> pastes;
    late List<MzCellCut> cuts;
    late List<MzCellClear> clears;
    late List<MzCellFill> fills;

    setUp(() {
      controller = MzTableController();
      pastes = [];
      cuts = [];
      clears = [];
      fills = [];
    });
    tearDown(() => controller.dispose());

    Future<void> pump(
      WidgetTester tester, {
      bool pinD = false,
      bool hideD = false,
    }) async {
      clipboard = TestClipboard()..install(tester);
      await pumpTable(
        tester,
        MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: 20,
            rowKey: (i) => i,
            indexOfRowKey: (key) => key as int,
          ),
          columns: [
            for (final id in ['a', 'b', 'c', 'd'])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(100),
                pin: pinD && id == 'd' ? MzColumnPin.leading : MzColumnPin.none,
                hidden: hideD && id == 'd',
                text: (i) => '$id$i',
              ),
          ],
          controller: controller,
          itemExtent: 40,
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(onEdit: (_) {}, onFill: fills.add),
          selection: const MzTableSelection.cells(),
          clipboard: MzTableClipboard(
            onPaste: pastes.add,
            onCut: cuts.add,
            onClear: clears.add,
          ),
        ),
        size: const Size(500, 400),
      );
      await tester.pump();
    }

    Offset cell(WidgetTester tester, int row, String column) =>
        cellRect(tester, dataRow(row), column)!.center;

    Future<void> mouseDrag(WidgetTester tester, Offset from, Offset to) async {
      final g = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
      await g.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump();
      await g.moveTo(to);
      await tester.pump();
      await g.up();
      await tester.pump();
      await tester.pump(kDoubleTapTimeout);
    }

    Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    // The paste is the app's to write: it starts at the column on screen
    // and goes on rightward in the display order (d, a).
    testWidgets('with a leading pin a paste continues rightward on screen', (
      tester,
    ) async {
      await pump(tester, pinD: true);
      expect(cell(tester, 5, 'd').dx, lessThan(cell(tester, 5, 'a').dx));
      await mouseDrag(tester, cell(tester, 5, 'd'), cell(tester, 5, 'd'));
      clipboard.text = 'x\ty\nz\tw';
      await ctrl(tester, LogicalKeyboardKey.keyV);
      expect((pastes.single.row, pastes.single.column), (5, 'd'));
      expect(pastes.single.values, [
        ['x', 'y'],
        ['z', 'w'],
      ]);
      // Ctrl+C reads the same order.
      await mouseDrag(tester, cell(tester, 1, 'd'), cell(tester, 2, 'a'));
      await ctrl(tester, LogicalKeyboardKey.keyC);
      expect(clipboard.text, 'd1\ta1\nd2\ta2');
    });

    group('when the last range no longer shows', () {
      // A range in a, then one in d, whose column the app then hides.
      Future<void> twoRanges(WidgetTester tester) async {
        await pump(tester);
        await mouseDrag(tester, cell(tester, 1, 'a'), cell(tester, 2, 'a'));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await mouseDrag(tester, cell(tester, 4, 'd'), cell(tester, 5, 'd'));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await pump(tester, hideD: true);
        expect(controller.range.ranges.last, const MzCellRange(4, 'd', 5, 'd'));
      }

      testWidgets('Delete clears the range that shows', (tester) async {
        await twoRanges(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.delete);
        await tester.pump();
        expect(clears.single.ranges, [const MzCellRange(1, 'a', 2, 'a')]);
      });

      testWidgets('a cut copies and cuts the same range', (tester) async {
        await twoRanges(tester);
        await ctrl(tester, LogicalKeyboardKey.keyX);
        expect(clipboard.text, 'a1\na2');
        expect(cuts.single.ranges, [const MzCellRange(1, 'a', 2, 'a')]);
      });

      testWidgets('the fill handle fills from the range it sits on', (
        tester,
      ) async {
        await twoRanges(tester);
        final corner =
            cellRect(tester, dataRow(2), 'a')!.bottomRight - const Offset(2, 2);
        await mouseDrag(tester, corner, cell(tester, 4, 'a'));
        expect(
          [for (final f in fills) (f.source, f.target)],
          const [(MzCellRange(1, 'a', 2, 'a'), MzCellRange(1, 'a', 4, 'a'))],
        );
      });
    });
  });
  group('mz_table_selection_rows_cells_test', () {
    test(
      'rows take a cell selection beside them; alone they select no cell',
      () {
        const rows = MzTableSelection.rows(
          selected: MzSelectedRows.none,
          cells: MzTableSelection.cells(range: false),
        );
        expect(rows.selectsRows, isTrue);
        expect(rows.selectsCells, isTrue);
        expect(rows.cellSelection?.range, isFalse);
        const alone = MzTableSelection.rows(selected: MzSelectedRows.none);
        expect(alone.selectsCells, isFalse);
        expect(alone.cellSelection, isNull);
        const cells = MzTableSelection.cells();
        expect(cells.cellSelection, same(cells));
      },
    );

    testWidgets('a click selects its row and its cell; the keys act on the '
        'rows', (tester) async {
      final rowsLog = <MzSelectedRows>[];
      final cellsLog = <MzCellRangeChange>[];
      await pumpTable(
        tester,
        _s5Table(rowsLog: rowsLog.add, cellsLog: cellsLog),
      );
      await clickFeatureCell(tester, 2, 1);
      expect(rowsLog.last, const MzSelectedRows({2}));
      expect(cellsLog.last.ranges, const [MzCellRange(2, 1, 2, 1)]);
      // The row shows selected, and its cell marked.
      expect(shownSelected(tester), {2});
      expect(renderRow(tester, dataRow(2)).debugSelectedCells, {1});
      await withKeyHeld(
        tester,
        LogicalKeyboardKey.shiftLeft,
        () => clickFeatureCell(tester, 4, 2),
      );
      expect(rowsLog.last, const MzSelectedRows({2, 3, 4}));
      expect(cellsLog.last.ranges, const [MzCellRange(2, 1, 4, 2)]);
      await withKeyHeld(
        tester,
        primaryModifier,
        () => tester.sendKeyEvent(LogicalKeyboardKey.keyA),
      );
      expect(rowsLog.last.keys, {for (var i = 0; i < 10; i++) i});
    });

    testWidgets('in cell focus Shift+Down extends the cell range over cells, '
        'the rows stay', (tester) async {
      final rowsLog = <MzSelectedRows>[];
      final cellsLog = <MzCellRangeChange>[];
      await pumpTable(
        tester,
        _s5Table(rowsLog: rowsLog.add, cellsLog: cellsLog),
      );
      await clickFeatureCell(tester, 2, 1);
      await withKeyHeld(
        tester,
        LogicalKeyboardKey.shiftLeft,
        () => tester.sendKeyEvent(LogicalKeyboardKey.arrowDown),
      );
      expect(rowsLog.last, const MzSelectedRows({2}));
      expect(cellsLog.last.ranges, const [MzCellRange(2, 1, 3, 1)]);
    });

    testWidgets('a new controller takes the selection over', (tester) async {
      final first = MzTableController();
      final second = MzTableController();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      Widget table(MzTableController controller) => MzTable.builder(
        rowCount: 10,
        rowKey: (i) => i,
        indexOfRowKey: (key) => key as int,
        columns: featureColumns(),
        itemExtent: featureRowHeight,
        controller: controller,
        selection: MzTableSelection.rows(
          selected: const MzSelectedRows({2, 3}),
          onChanged: (_) {},
          cells: const MzTableSelection.cells(),
        ),
      );
      await pumpTable(tester, table(first));
      expect(shownSelected(tester), {2, 3});
      await pumpTable(tester, table(second));
      expect(shownSelected(tester), {2, 3});
      // The range marks follow the new controller's cell selection.
      await clickFeatureCell(tester, 5, 1);
      expect(second.range.ranges, const [MzCellRange(5, 1, 5, 1)]);
      expect(first.range.ranges, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with a checkbox column, the row selection paints it', (
      tester,
    ) async {
      final log = <MzSelectedRows>[];
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 10,
          rowKey: (i) => i,
          indexOfRowKey: (key) => key as int,
          columns: featureColumns(),
          itemExtent: featureRowHeight,
          navigation: const MzTableNavigation.cells(),
          selection: MzTableSelection.rows(
            selected: const MzSelectedRows({2}),
            onChanged: (change) =>
                log.add(change.applyTo(const MzSelectedRows({2}))),
            checkboxColumn: const MzCheckboxColumn(),
            cells: const MzTableSelection.cells(),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(shownSelected(tester), {2});
      final row4 = tester.getRect(dataRow(4));
      await tester.tapAt(Offset(row4.left + 20, row4.center.dy));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(log.last, const MzSelectedRows({2, 4}));
    });
  });

  group('regressions & coverage', () {
    testWidgets('tapping fill handle without dragging does not leave '
        'isDraggingFill stuck so Escape still leaves one cell', (tester) async {
      final ctrl = MzTableController();
      addTearDown(ctrl.dispose);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 6,
          rowKey: (i) => i,
          controller: ctrl,
          columns: [
            for (final id in ['a', 'b'])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(100),
                text: (i) => '$id$i',
              ),
          ],
          itemExtent: 30,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          editing: MzTableEditing(onEdit: (_) {}, onFill: (_) {}),
        ),
      );
      final r0 = tester.getRect(dataRow(0));
      await tester.tapAt(Offset(r0.left + 40, r0.center.dy));
      await tester.pump(kDoubleTapTimeout);
      expect(ctrl.range.ranges, const [MzCellRange(0, 'a', 0, 'a')]);
      // Tap (down + up without moving) on the fill handle at bottom-right.
      await tester.tapAt(Offset(r0.left + 98, r0.bottom - 2));
      await tester.pump();
      ctrl.range.setRange(const MzCellRange(0, 'a', 2, 'a'));
      // Escape is not swallowed by a stuck fill-drag state.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(ctrl.range.ranges, const [MzCellRange(0, 'a', 0, 'a')]);
    });

    testWidgets(
      'dragging the fill handle paints a live preview over target rows and '
      'clears on drop or Escape',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final fills = <MzCellFill>[];
        const accent = Color(0xff1166cc);
        const selTint = Color(0x331166cc);
        await pumpTable(
          tester,
          MzTableTheme(
            data: MzTableThemeData(
              cellTheme: MzTableCellThemeData(
                fillHandleColor: accent,
                color: WidgetStateProperty.resolveWith(
                  (states) =>
                      states.contains(WidgetState.selected) ? selTint : null,
                ),
              ),
            ),
            child: MzTable.builder(
              controller: ctrl,
              rowCount: 6,
              rowKey: (i) => i,
              columns: [
                for (final id in const ['a', 'b'])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$id$i',
                  ),
              ],
              itemExtent: 30,
              navigation: const MzTableNavigation.cells(),
              selection: const MzTableSelection.cells(),
              editing: MzTableEditing(onEdit: (_) {}, onFill: fills.add),
            ),
          ),
        );
        // Select row 1 col 'a' so we can test dragging both down and up.
        final r1 = tester.getRect(dataRow(1));
        await tester.tapAt(Offset(r1.left + 40, r1.center.dy));
        await tester.pump(kDoubleTapTimeout);
        expect(ctrl.range.ranges, const [MzCellRange(1, 'a', 1, 'a')]);

        const previewCell = Rect.fromLTWH(0, 0, 100, 30);
        PaintPattern paintsPreview() => paints
          ..save()
          ..rect(rect: previewCell, color: selTint)
          ..line(color: accent);
        final rows = rowsOf(tester, role: MzTableRowRole.data);
        expect(rows[2], isNot(paintsPreview()));
        expect(rows[3], isNot(paintsPreview()));

        // Drag the fill handle from row 1 down to row 3.
        final drag = await tester.startGesture(
          Offset(r1.left + 98, r1.bottom - 2),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveTo(Offset(r1.left + 98, r1.bottom + 45));
        await tester.pump();
        // Rows 2 and 3 show the live preview tint + dashed outline while
        // onFill has not fired yet.
        expect(fills, isEmpty);
        expect(rows[2], paintsPreview());
        expect(rows[3], paintsPreview());

        // Drag upward past row 1 to row 0: row 0 previews, rows 2..3 clear.
        await drag.moveTo(Offset(r1.left + 98, r1.top - 15));
        await tester.pump();
        expect(rows[0], paintsPreview());
        expect(rows[2], isNot(paintsPreview()));
        expect(rows[3], isNot(paintsPreview()));

        // Escape cancels drag and clears preview without firing onFill.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(fills, isEmpty);
        expect(rows[0], isNot(paintsPreview()));
        await drag.up();
        await tester.pump(kDoubleTapTimeout);

        // A completed downward drag clears preview and fires onFill.
        final drag2 = await tester.startGesture(
          Offset(r1.left + 98, r1.bottom - 2),
          kind: PointerDeviceKind.mouse,
        );
        await drag2.moveTo(Offset(r1.left + 98, r1.bottom + 45));
        await tester.pump();
        expect(rows[3], paintsPreview());
        await drag2.up();
        await tester.pump();
        expect(fills, hasLength(1));
        expect(fills.single.target, const MzCellRange(1, 'a', 3, 'a'));
      },
    );

    testWidgets('fill handle hit-test and cursor include lower half of '
        'fillHandleReach below the row seam', (tester) async {
      final ctrl = MzTableController();
      addTearDown(ctrl.dispose);
      final fills = <MzCellFill>[];
      await pumpTable(
        tester,
        MzTable.builder(
          controller: ctrl,
          rowCount: 6,
          rowKey: (i) => i,
          columns: [
            for (final id in const ['a', 'b'])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(100),
                text: (i) => '$id$i',
              ),
          ],
          itemExtent: 30,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          editing: MzTableEditing(onEdit: (_) {}, onFill: fills.add),
        ),
      );
      final r1 = tester.getRect(dataRow(1));
      await tester.tapAt(Offset(r1.left + 40, r1.center.dy));
      await tester.pump(kDoubleTapTimeout);
      expect(ctrl.range.ranges, const [MzCellRange(1, 'a', 1, 'a')]);

      // 3 px below row 1's bottom seam (inside row 2, within fillHandleReach).
      final belowSeam = Offset(r1.left + 99, r1.bottom + 3);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: belowSeam);
      await tester.pump();
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.precise,
      );
      await mouse.down(belowSeam);
      await mouse.moveTo(Offset(r1.left + 99, r1.bottom + 75));
      await tester.pump();
      await mouse.up();
      await tester.pump();
      expect(fills, hasLength(1));
      expect(fills.single.source, const MzCellRange(1, 'a', 1, 'a'));
      expect(fills.single.target, const MzCellRange(1, 'a', 4, 'a'));
    });

    testWidgets(
      'cell-range drag skips parked rows under MzMountPacing without dead '
      'zones or stale trailing-pin indices',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var batch = 0;
        late StateSetter rebuild;

        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              final grouped = batch == 0;
              return MzTable(
                controller: ctrl,
                delegate: MzTableBuilderDelegate(
                  dataVersion: batch,
                  rowCount: grouped ? 8 : 5,
                  rowKey: (i) => 'b$batch-$i',
                  rowKindAt: grouped
                      ? (i) => i == 1
                            ? const MzTableRowKind.group(level: 0)
                            : MzTableRowKind.row
                      : null,
                  groupRowOf: grouped ? (i) => i >= 1 ? 1 : null : null,
                  groupAt: grouped
                      ? (i) => i == 1
                            ? const MzTableGroup(
                                key: 'g0',
                                columnId: 'a',
                                value: 'G0',
                                depth: 0,
                                count: 6,
                                collapsed: false,
                              )
                            : null
                      : null,
                ),
                itemExtent: 40,
                performance: const MzTablePerformance(
                  pacing: MzMountPacing(
                    progressiveMounting: true,
                    chunkedMountBudget: 4,
                  ),
                ),
                pinning: const MzTablePinning(trailingRowCount: 1),
                navigation: const MzTableNavigation.cells(),
                selection: const MzTableSelection.cells(),
                columns: [
                  for (final id in const ['a', 'b'])
                    MzColumn(
                      id: id,
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => '$id$batch-$i',
                    ),
                ],
              );
            },
          ),
          size: const Size(300, 320),
        );

        // Replace batch 0 (which has a group row at index 1 and 8 rows) with
        // batch 1 (5 pure data rows), parking batch-0 rows in RenderMzSliver.
        rebuild(() => batch = 1);
        await tester.pump();
        expect(tester.takeException(), isNull);

        final sliver = tester.renderObject<RenderSliver>(find.byType(MzSliver));
        var parkedBatch0 = 0;
        void countParked(RenderObject n) {
          if (n is RenderMzTableRow && '${n.rowKey}'.startsWith('b0-')) {
            parkedBatch0++;
          } else {
            n.visitChildren(countParked);
          }
        }

        sliver.visitChildren(countParked);
        expect(parkedBatch0, greaterThan(0));

        // Drag from live row 0 col 'a' across live row 1 (where batch-0's
        // parked group header sat) through live row 3 col 'b'.
        final r0 = mzGlobalRectOf(mzDataRowWhere(sliver, (r) => r.index == 0))!;
        final r1 = mzGlobalRectOf(mzDataRowWhere(sliver, (r) => r.index == 1))!;
        final r2 = mzGlobalRectOf(mzDataRowWhere(sliver, (r) => r.index == 2))!;
        final r3 = mzGlobalRectOf(mzDataRowWhere(sliver, (r) => r.index == 3))!;

        final drag = await tester.startGesture(
          Offset(r0.left + 40, r0.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(ctrl.range.ranges, const [MzCellRange(0, 'a', 0, 'a')]);

        await drag.moveTo(Offset(r1.left + 160, r1.center.dy));
        await tester.pump();
        expect(ctrl.range.ranges, const [MzCellRange(0, 'a', 1, 'b')]);

        await drag.moveTo(Offset(r2.left + 160, r2.center.dy));
        await tester.pump();
        expect(ctrl.range.ranges, const [MzCellRange(0, 'a', 2, 'b')]);

        await drag.moveTo(Offset(r3.left + 160, r3.center.dy));
        await tester.pump();
        expect(ctrl.range.ranges, const [MzCellRange(0, 'a', 3, 'b')]);

        await drag.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'cell-range drag and edge auto-scroll skip kept-alive offstage rows',
      (tester) async {
        final ctrl = MzTableController();
        final scroll = ScrollController();
        addTearDown(ctrl.dispose);
        addTearDown(scroll.dispose);

        await pumpTable(
          tester,
          MzTable.builder(
            controller: ctrl,
            rowCount: 30,
            rowKey: (i) => 'r-$i',
            itemExtent: 40,
            verticalDetails: ScrollableDetails.vertical(controller: scroll),
            navigation: const MzTableNavigation.cells(),
            selection: const MzTableSelection.cells(),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(120),
                cellBuilder: (_, v) => _KeepAliveSelectionCell(
                  label: 'a${v.row}',
                  keepAlive: v.row < 4,
                ),
              ),
              MzColumn(
                id: 'b',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'b$i',
              ),
            ],
          ),
          size: const Size(300, 200),
        );

        // Scroll far past rows 0..3 so AutomaticKeepAlive buckets them
        // offstage in RenderMzSliver._keptAlive while rows 15..18 are live.
        scroll.jumpTo(600);
        await tester.pumpAndSettle();

        final sliver = tester.renderObject<RenderSliver>(find.byType(MzSliver));
        var keptAliveRow0 = 0;
        void countKept(RenderObject n) {
          if (n is RenderMzTableRow &&
              n.role == MzTableRowRole.data &&
              n.index == 0) {
            keptAliveRow0++;
          } else {
            n.visitChildren(countKept);
          }
        }

        sliver.visitChildren(countKept);
        expect(keptAliveRow0, 1);

        final r15 = mzGlobalRectOf(
          mzDataRowWhere(sliver, (r) => r.index == 15),
        )!;
        final r17 = mzGlobalRectOf(
          mzDataRowWhere(sliver, (r) => r.index == 17),
        )!;

        // Direct drag across live rows 15..17 never snaps to kept-alive rows.
        final drag = await tester.startGesture(
          Offset(r15.left + 40, r15.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(ctrl.range.ranges, const [MzCellRange(15, 'a', 15, 'a')]);

        await drag.moveTo(Offset(r17.left + 160, r17.center.dy));
        await tester.pump();
        expect(ctrl.range.ranges, const [MzCellRange(15, 'a', 17, 'b')]);

        // Hold near the bottom edge so _pressScrolled -> _cellNear runs while
        // edge auto-scrolling: focus row must advance >= 17, never jump to
        // offstage rows 0..3.
        final startOffset = scroll.offset;
        await drag.moveTo(const Offset(180, 196));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          final active = ctrl.range.ranges.single;
          expect(active.anchorRow, 15);
          expect(active.focusRow, greaterThanOrEqualTo(15));
        }
        expect(scroll.offset, greaterThan(startOffset));
        expect(ctrl.range.ranges.single.focusRow, greaterThan(17));

        await drag.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _KeepAliveSelectionCell extends StatefulWidget {
  const _KeepAliveSelectionCell({required this.label, required this.keepAlive});

  final String label;
  final bool keepAlive;

  @override
  State<_KeepAliveSelectionCell> createState() =>
      _KeepAliveSelectionCellState();
}

class _KeepAliveSelectionCellState extends State<_KeepAliveSelectionCell>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keepAlive;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Text(widget.label);
  }
}
