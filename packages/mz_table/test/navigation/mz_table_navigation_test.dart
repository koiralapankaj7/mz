import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/edit_harness.dart' hide tapCell;
import '../support/keys_table.dart';
import '../support/table_harness.dart';

String _text(int row) => '$row';

const _s1Count = 40;

final _s1Columns = <MzColumnNode>[
  for (final id in ['a', 'b', 'c', 'd'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      text: (i) => '$id$i',
    ),
];

MzTableController _s1Controller() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  return controller;
}

Future<ScrollController> _s1Pump(
  WidgetTester tester,
  MzTableController controller, {
  bool cells = true,
  bool focusOnEntry = false,
  bool revealFocusedCells = false,
  bool Function(MzTableVicinity cell)? canActivate,
  List<MzColumnNode>? columns,
  MzTablePinning? pinning,
  ScrollController? leadingArea,
  ScrollController? horizontal,
}) async {
  final vertical = ScrollController();
  addTearDown(vertical.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: Column(
            children: [
              const Focus(key: ValueKey('above'), child: Text('above')),
              SizedBox(
                width: 500,
                height: 300,
                child: MzTable.builder(
                  rowCount: _s1Count,
                  rowKey: (i) => i,
                  indexOfRowKey: (key) => key as int,
                  controller: controller,
                  columns: columns ?? _s1Columns,
                  pinning: pinning,
                  verticalDetails: ScrollableDetails.vertical(
                    controller: vertical,
                  ),
                  horizontalDetails: horizontal == null
                      ? null
                      : ScrollableDetails.horizontal(controller: horizontal),
                  leadingAreaDetails: leadingArea == null
                      ? null
                      : ScrollableDetails.horizontal(controller: leadingArea),
                  navigation: cells
                      ? MzTableNavigation.cells(
                          focusOnEntry: focusOnEntry,
                          revealFocusedCells: revealFocusedCells,
                          canActivate: canActivate,
                        )
                      : const MzTableNavigation.rows(),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return vertical;
}

Future<void> _s1Key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  await tester.pump();
}

/// A tap on the cell of column [id] in data row [row].
Future<void> _s1TapCell(WidgetTester tester, int row, Object id) async {
  await tester.tapAt(cellRect(tester, dataRow(row), id)!.center);
  await tester.pump();
}

Future<void> _s1FocusAbove(WidgetTester tester) async {
  Focus.of(tester.element(find.text('above'))).requestFocus();
  await tester.pump();
}

/// Where the cursor is: "row/column", or "none".
String _s1At(MzTableController controller) => switch (controller.cursor.value) {
  final p? when !p.isHeader && p.column != null => '${p.row}/${p.column}',
  _ => 'none',
};

bool _s1ByKeyboard(MzTableController controller) =>
    controller.cursor.value?.byKeyboard ?? false;

bool _s3NotB(MzTableVicinity cell) => cell.column != 'b';

void _s6Reveal(GlobalKey key) =>
    key.currentContext!.findRenderObject()!.showOnScreen();

final _s7Columns = <MzColumnNode>[
  MzColumn(
    id: 'id',
    title: 'ID',
    width: const MzColumnWidth.fixed(80),
    pin: MzColumnPin.leading,
    text: (i) => '$i',
  ),
  MzColumn(
    id: 'name',
    title: 'Name',
    width: const MzColumnWidth.fixed(300),
    text: (i) => 'n$i',
    editor: textEditor,
  ),
  for (var c = 0; c < 2; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: const MzColumnWidth.fixed(150),
      text: (i) => 'c$c-$i',
    ),
  MzColumn(
    id: 'amount',
    title: 'Amount',
    width: const MzColumnWidth.fixed(300),
    numeric: true,
    text: (i) => '${i * 100}',
  ),
  MzColumn(
    id: 'last',
    title: 'Last',
    width: const MzColumnWidth.fixed(150),
    text: (i) => 'last-$i',
  ),
];

/// Ids 0, 1, 2, 3, 1, 5: item 1 shows at rows 1 and 4.
const _s8Ids = [0, 1, 2, 3, 1, 5];

/// Rows keyed `p<i>` by their place; an item's id finds its first row.
MzTableDelegate _s8Places(List<int> ids) {
  final index = <Object, int>{
    for (var i = ids.length - 1; i >= 0; i--) ...{'p$i': i, ids[i]: i},
  };
  return MzTableBuilderDelegate(
    rowCount: ids.length,
    rowKey: (i) => 'p$i',
    indexOfRowKey: (key) => index[key],
    dataVersion: ids,
  );
}

List<MzColumnNode> _s8Columns(List<int> ids) => [
  for (final id in ['a', 'b'])
    MzColumn(
      id: id,
      title: id,
      width: const MzColumnWidth.fixed(100),
      text: (row) => '$id${ids[row]}',
      editor: textEditor,
    ),
];

Future<void> _s8Tap(WidgetTester tester, int place) async {
  await tester.tapAt(cellRect(tester, dataRow(place), 'a')!.center);
  await tester.pump();
}

Future<void> _s8Key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

class _S8HitCounter {
  int hits = 0;
}

/// Counts the hit tests that pass through it (all of the view's).
class _S8CountHits extends SingleChildRenderObjectWidget {
  const _S8CountHits({required this.counter, required super.child});

  final _S8HitCounter counter;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _S8RenderCountHits(counter);
}

class _S8RenderCountHits extends RenderProxyBox {
  _S8RenderCountHits(this.counter);

  final _S8HitCounter counter;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    counter.hits++;
    return super.hitTest(result, position: position);
  }
}

final _s9Pressed = <int>[];

Widget _s9Button(BuildContext context, MzTableVicinity cell) => TextButton(
  onPressed: () => _s9Pressed.add(cell.row),
  child: Text('Open ${cell.row}'),
);

void main() {
  group('mz_table_navigation_test', () {
    test('rows move a row cursor; cells a cell cursor that reveals', () {
      const rows = MzTableNavigation.rows();
      expect(rows.focusMode, MzCellFocusMode.row);
      expect(rows.revealFocusedCells, isFalse);
      expect(rows.canActivate, isNull);
      const cells = MzTableNavigation.cells();
      expect(cells.focusMode, MzCellFocusMode.cell);
      expect(cells.revealFocusedCells, isTrue);
      expect(cells.focusOnEntry, isFalse);
      expect(cells.handsFocusOn, isTrue);
      expect(cells.header, isTrue, reason: 'the keys reach the header');
      expect(rows.header, isTrue);
    });

    test('the reports carry the row, its key, the column and the cause', () {
      const change = MzCursorChange(
        row: 3,
        rowKey: 'k3',
        column: 'a',
        cause: SelectionChangedCause.tap,
      );
      expect(change.row, 3);
      expect(change.rowKey, 'k3');
      expect(change.cause, SelectionChangedCause.tap);
      expect(
        const MzCursorPastEnd(row: 9, column: 'a').cause,
        SelectionChangedCause.keyboard,
      );
      expect(const MzCellActivate(row: 1, column: 'b').column, 'b');
    });

    testWidgets('focusOnEntry puts the cursor on the first cell as the table '
        'takes the focus', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final node = FocusNode();
      addTearDown(node.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MzTable.builder(
            rowCount: 5,
            columns: const [MzColumn(id: 'a', text: _text)],
            controller: controller,
            focusNode: node,
            navigation: const MzTableNavigation.cells(focusOnEntry: true),
          ),
        ),
      );
      expect(controller.cursor.value, isNull);
      node.requestFocus();
      await tester.pump();
      expect(controller.cursor.value?.row, 0);
      expect(controller.cursor.value?.column, 'a');
    });

    // Review list 56 (ruled 2026-11-26): one setting keeps the keys off the
    // header (legacy's MzTableHeader(focusable: false), AG Grid's
    // suppressHeaderFocus); the mouse still sorts there.
    for (final header in [true, false]) {
      testWidgets('header: $header: Up from the first row '
          '${header ? 'reaches' : 'stays off'} the header', (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final handle = tester.ensureSemantics();
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 5,
            columns: const [MzColumn(id: 'a', title: 'A', text: _text)],
            controller: controller,
            navigation: MzTableNavigation.cells(header: header),
          ),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.cursor.value?.row, 0);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(controller.cursor.value?.isHeader, header);
        // A screen reader focuses the header cells the keys reach only.
        final cell = find.semantics.byLabel('A').evaluate().single;
        expect(
          cell.getSemanticsData().hasAction(SemanticsAction.focus),
          header,
        );
        handle.dispose();
      });
    }
  });
  group('mz_table_navigation_cell_focus_test', () {
    group('canActivate', () {
      // Column b never takes the focus; row 2 takes it only in column d.
      bool canActivate(MzTableVicinity cell) =>
          cell.column != 'b' && (cell.row != 2 || cell.column == 'd');

      testWidgets('arrows and Home / End skip the cells it refuses', (
        tester,
      ) async {
        final controller = _s1Controller();
        await _s1Pump(tester, controller, canActivate: canActivate);
        await _s1TapCell(tester, 0, 'a');
        expect(_s1At(controller), '0/a');
        await _s1Key(tester, LogicalKeyboardKey.arrowRight);
        expect(_s1At(controller), '0/c', reason: 'b is skipped');
        await _s1Key(tester, LogicalKeyboardKey.arrowDown);
        await _s1Key(tester, LogicalKeyboardKey.arrowDown);
        expect(_s1At(controller), '3/c', reason: 'row 2 refuses c');
        await _s1Key(tester, LogicalKeyboardKey.arrowLeft);
        await _s1Key(tester, LogicalKeyboardKey.arrowLeft);
        expect(_s1At(controller), '3/a', reason: 'nothing left of a: it stays');
        await _s1Key(tester, LogicalKeyboardKey.arrowUp);
        expect(_s1At(controller), '1/a');
        await _s1Key(tester, LogicalKeyboardKey.end);
        expect(_s1At(controller), '1/d');
        await _s1Key(tester, LogicalKeyboardKey.home);
        expect(_s1At(controller), '1/a');
      });

      testWidgets('Tab goes to the next cell it allows and leaves at the end', (
        tester,
      ) async {
        final controller = _s1Controller();
        await _s1Pump(tester, controller, canActivate: canActivate);
        await _s1TapCell(tester, 1, 'c');
        final stops = <String>[];
        for (var i = 0; i < 3; i++) {
          await _s1Key(tester, LogicalKeyboardKey.tab);
          stops.add(_s1At(controller));
        }
        expect(stops, ['1/d', '2/d', '3/a']);
        await _s1Key(tester, LogicalKeyboardKey.tab, shift: true);
        expect(_s1At(controller), '2/d');

        controller.cursor.focusCell(_s1Count - 1, 'd');
        await tester.pump();
        final table = FocusManager.instance.primaryFocus;
        await _s1Key(tester, LogicalKeyboardKey.tab);
        expect(FocusManager.instance.primaryFocus, isNot(table));
      });

      // Legacy's "taps respect canActivate" (navigation/mz_cell_cursor
      // _navigation_test.dart): a press on a refused cell takes no cursor,
      // a press on an allowed one does.
      testWidgets('a tap on a cell it refuses takes no cursor', (tester) async {
        final controller = _s1Controller();
        await _s1Pump(tester, controller, canActivate: canActivate);
        await _s1TapCell(tester, 0, 'b');
        expect(_s1At(controller), 'none');
        await _s1TapCell(tester, 1, 'c');
        expect(_s1At(controller), '1/c');
        await _s1TapCell(tester, 2, 'a');
        expect(_s1At(controller), '1/c', reason: 'row 2 takes it only in d');
      });

      testWidgets('the first key lands on the first cell it allows', (
        tester,
      ) async {
        final controller = _s1Controller();
        await _s1Pump(
          tester,
          controller,
          canActivate: (cell) => cell.column == 'c',
        );
        await _s1FocusAbove(tester);
        await _s1Key(tester, LogicalKeyboardKey.tab);
        expect(_s1At(controller), 'none');
        await _s1Key(tester, LogicalKeyboardKey.arrowDown);
        expect(_s1At(controller), '0/c');
      });

      // The app focused a row (a cursor on no cell) before any cell took the
      // focus: the keys go on from that row, as from a focused cell.
      for (final entry in [false, true]) {
        testWidgets('with no cell, the keys go on from the focused row'
            '${entry ? ' (focusOnEntry)' : ''}', (tester) async {
          final controller = _s1Controller();
          await _s1Pump(
            tester,
            controller,
            focusOnEntry: entry,
            canActivate: (cell) => cell.column != 'a',
          );
          controller.cursor.focusCell(6, null);
          await tester.pump();
          await _s1FocusAbove(tester);
          await _s1Key(tester, LogicalKeyboardKey.tab);
          if (entry) expect(_s1At(controller), '6/b');
          await _s1Key(tester, LogicalKeyboardKey.arrowDown);
          expect(_s1At(controller), '7/b');
        });
      }
    });

    testWidgets(
      'a tap focuses a cell for the pointer, a key for the keyboard',
      (tester) async {
        final controller = _s1Controller();
        await _s1Pump(tester, controller);
        await _s1TapCell(tester, 1, 'b');
        expect(_s1At(controller), '1/b');
        expect(_s1ByKeyboard(controller), isFalse);
        await _s1Key(tester, LogicalKeyboardKey.arrowDown);
        expect(_s1ByKeyboard(controller), isTrue);
        await _s1TapCell(tester, 4, 'a');
        expect(_s1ByKeyboard(controller), isFalse);
      },
    );

    group('focusOnEntry', () {
      testWidgets('Tab into the table focuses its first cell', (tester) async {
        final controller = _s1Controller();
        await _s1Pump(
          tester,
          controller,
          focusOnEntry: true,
          canActivate: (cell) => cell.column != 'a',
        );
        await _s1FocusAbove(tester);
        await _s1Key(tester, LogicalKeyboardKey.tab);
        expect(_s1At(controller), '0/b');
        expect(_s1ByKeyboard(controller), isTrue);
      });

      testWidgets('coming back brings the focused cell, scrolled into view', (
        tester,
      ) async {
        final controller = _s1Controller();
        final vertical = await _s1Pump(tester, controller, focusOnEntry: true);
        await _s1FocusAbove(tester);
        await _s1Key(tester, LogicalKeyboardKey.tab);
        for (var i = 0; i < 20; i++) {
          await _s1Key(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(_s1At(controller), '20/a');
        await _s1FocusAbove(tester);
        vertical.jumpTo(0);
        await tester.pump();
        expect(columnTexts(tester, 'a'), isNot(contains('a20')));
        await _s1Key(tester, LogicalKeyboardKey.tab);
        expect(_s1At(controller), '20/a');
        await tester.pumpAndSettle();
        expect(vertical.offset, greaterThan(0));
        expect(columnTexts(tester, 'a'), contains('a20'));
      });

      // Audit 10 L10-1 (A10-3): the focus coming back reveals the row the
      // cursor's key is at now, not the index it was set at.
      testWidgets('coming back after a sort scrolls to the row by its key', (
        tester,
      ) async {
        final controller = _s1Controller();
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        final order = ValueNotifier([for (var i = 0; i < _s1Count; i++) i]);
        addTearDown(order.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Column(
                children: [
                  const Focus(key: ValueKey('above'), child: Text('above')),
                  SizedBox(
                    width: 500,
                    height: 300,
                    child: ValueListenableBuilder(
                      valueListenable: order,
                      builder: (context, keys, _) => MzTable.builder(
                        rowCount: _s1Count,
                        rowKey: (i) => keys[i],
                        indexOfRowKey: (key) => keys.indexOf(key as int),
                        controller: controller,
                        columns: [
                          MzColumn(
                            id: 'a',
                            width: const MzColumnWidth.fixed(100),
                            text: (i) => 'a${keys[i]}',
                          ),
                        ],
                        verticalDetails: ScrollableDetails.vertical(
                          controller: vertical,
                        ),
                        navigation: const MzTableNavigation.cells(
                          focusOnEntry: true,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await _s1FocusAbove(tester);
        await _s1Key(tester, LogicalKeyboardKey.tab);
        expect(controller.cursor.value?.rowKey, 0);
        await _s1FocusAbove(tester);
        // The app sorts the other way: key 0 is the last row now.
        order.value = order.value.reversed.toList();
        await tester.pump();
        await _s1Key(tester, LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(vertical.offset, greaterThan(0));
        expect(columnTexts(tester, 'a'), contains('a0'));
      });

      testWidgets('a tap brings the focus for the pointer', (tester) async {
        final controller = _s1Controller();
        await _s1Pump(tester, controller, focusOnEntry: true);
        await _s1TapCell(tester, 3, 'c');
        expect(_s1At(controller), '3/c');
        expect(_s1ByKeyboard(controller), isFalse);
      });

      testWidgets('a move without the keyboard counts as a tap', (
        tester,
      ) async {
        final controller = _s1Controller();
        await _s1Pump(tester, controller, focusOnEntry: true);
        // A tap on a widget in the cell, handled by the app.
        controller.cursor.focusCell(3, 'c');
        await tester.pump();
        expect(_s1At(controller), '3/c');
        expect(_s1ByKeyboard(controller), isFalse);
      });

      testWidgets(
        'a tap on the focused cell of an unfocused table focuses it',
        (tester) async {
          final controller = _s1Controller();
          await _s1Pump(tester, controller, focusOnEntry: true);
          await _s1TapCell(tester, 3, 'c');
          final table = FocusManager.instance.primaryFocus;
          await _s1FocusAbove(tester);
          expect(table!.hasFocus, isFalse);
          await _s1TapCell(tester, 3, 'c');
          expect(table.hasPrimaryFocus, isTrue);
          expect(_s1At(controller), '3/c');
          expect(_s1ByKeyboard(controller), isFalse);
        },
      );

      testWidgets('off by default: the first key places the cell', (
        tester,
      ) async {
        final controller = _s1Controller();
        await _s1Pump(tester, controller);
        await _s1FocusAbove(tester);
        await _s1Key(tester, LogicalKeyboardKey.tab);
        expect(_s1At(controller), 'none');
      });
    });

    // A table that starts to navigate cells goes on from its row focus (the
    // row the keys left with row navigation), not from the first row.
    group('a cursor the table starts with', () {
      for (final entry in [false, true]) {
        for (final old in [false, true]) {
          testWidgets('starts at the row focus'
              '${old ? ', keeping its column' : ''}'
              '${entry ? ' (focusOnEntry)' : ''}', (tester) async {
            final controller = _s1Controller();
            await _s1Pump(tester, controller, cells: false);
            controller.cursor.focusCell(12, old ? 'c' : null);
            await _s1Pump(tester, controller, focusOnEntry: entry);
            await _s1FocusAbove(tester);
            await _s1Key(tester, LogicalKeyboardKey.tab);
            if (entry) expect(_s1At(controller), old ? '12/c' : '12/a');
            await _s1Key(tester, LogicalKeyboardKey.arrowDown);
            expect(_s1At(controller), old ? '13/c' : '13/a');
          });
        }
      }

      testWidgets('without a row focus the cursor keeps its cell', (
        tester,
      ) async {
        final controller = _s1Controller();
        await _s1Pump(tester, controller, cells: false);
        controller.cursor.focusCell(3, 'c');
        await _s1Pump(tester, controller);
        expect(_s1At(controller), '3/c');
      });

      testWidgets("a column the focus may not take gives the row's first", (
        tester,
      ) async {
        final controller = _s1Controller();
        await _s1Pump(tester, controller, cells: false);
        controller.cursor.focusCell(7, null);
        await _s1Pump(
          tester,
          controller,
          canActivate: (cell) => cell.column != 'a',
        );
        await _s1FocusAbove(tester);
        await _s1Key(tester, LogicalKeyboardKey.tab);
        // The first key goes on from the row's first cell the focus takes.
        await _s1Key(tester, LogicalKeyboardKey.arrowDown);
        expect(_s1At(controller), '8/b');
      });
    });

    group('revealFocusedCells', () {
      late FocusNode node;
      setUp(() => node = FocusNode(debugLabel: 'button'));
      tearDown(() => node.dispose());

      Widget cellOf(String id, int row, String focusId) =>
          id == focusId && row == 0
          ? Focus(focusNode: node, child: const Text('button'))
          : Text('$id$row');

      List<MzColumnNode> wide() => [
        for (final id in ['a', 'b', 'c', 'd', 'e'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(150),
            cellBuilder: (_, cell) => cellOf(id, cell.row, 'd'),
          ),
      ];

      testWidgets('a widget taking the focus scrolls its cell into view', (
        tester,
      ) async {
        final controller = _s1Controller();
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await _s1Pump(
          tester,
          controller,
          columns: wide(),
          revealFocusedCells: true,
          horizontal: horizontal,
        );
        // d spans 450 to 600 of a 500 wide table.
        expect(horizontal.offset, 0);
        node.requestFocus();
        await tester.pumpAndSettle();
        expect(horizontal.offset, 100);
      });

      testWidgets('a scroll area scrolls to show the focused cell', (
        tester,
      ) async {
        final controller = _s1Controller();
        final area = ScrollController();
        addTearDown(area.dispose);
        await _s1Pump(
          tester,
          controller,
          revealFocusedCells: true,
          leadingArea: area,
          pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(150)),
          columns: [
            for (final id in ['a', 'b', 'c'])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(100),
                pin: MzColumnPin.leadingScrollArea,
                cellBuilder: (_, cell) => cellOf(id, cell.row, 'c'),
              ),
            MzColumn(
              id: 'd',
              width: const MzColumnWidth.fixed(300),
              text: (i) => 'd$i',
            ),
          ],
        );
        expect(area.offset, 0);
        node.requestFocus();
        await tester.pumpAndSettle();
        expect(area.offset, 150);
      });
    });
  });
  group('mz_table_navigation_far_rows_test', () {
    late MzTableController c;

    Future<void> pump(
      WidgetTester tester, {
      required int count,
      required int target,
    }) {
      c = MzTableController();
      addTearDown(c.dispose);
      return pumpKeys(
        tester,
        MzTable.builder(
          rowCount: count,
          rowKey: (i) => i,
          controller: c,
          columns: keyColumns(['a', 'b']),
          navigation: MzTableNavigation.cells(
            // Only row 0 and row [target] take the focus.
            canActivate: (cell) => cell.row == 0 || cell.row == target,
          ),
        ),
      );
    }

    testWidgets('control: Tab reaches a focusable row 100 rows on', (
      tester,
    ) async {
      await pump(tester, count: 200, target: 100);
      await tapCell(tester, 0, 100); // b0, the row's last cell
      expect(c.cursor.value!.column, 'b');
      await key(tester, LogicalKeyboardKey.tab);
      expect(c.cursor.value!.rowKey, 100);
    });

    testWidgets('Tab reaches a focusable row 600 rows on', (tester) async {
      await pump(tester, count: 700, target: 600);
      await tapCell(tester, 0, 100);
      await key(tester, LogicalKeyboardKey.tab);
      expect(c.cursor.value!.rowKey, 600);
    });

    testWidgets('Down reaches a focusable row 5000 rows on', (tester) async {
      await pump(tester, count: 5100, target: 5000);
      await tapCell(tester, 0, 0);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(c.cursor.value!.rowKey, 5000);
    });
  });
  group('mz_table_navigation_refused_focus_test', () {
    late MzTableController c;

    Future<void> pump(WidgetTester tester, {required bool refuseB}) => pumpKeys(
      tester,
      MzTable.builder(
        rowCount: 6,
        rowKey: (i) => i,
        controller: c,
        columns: keyColumns(['a', 'b', 'c']),
        navigation: MzTableNavigation.cells(
          canActivate: refuseB ? _s3NotB : null,
        ),
      ),
    );

    setUp(() => c = MzTableController());
    tearDown(() => c.dispose());

    testWidgets('control: Down moves from b2 while b may focus', (
      tester,
    ) async {
      await pump(tester, refuseB: false);
      await tapCell(tester, 2, 100);
      expect(c.cursor.value!.column, 'b');
      await pump(tester, refuseB: false);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(c.cursor.value!.rowKey, 3);
    });

    testWidgets('settings that refuse column b: Down still moves, onto a cell '
        'that takes the focus', (tester) async {
      await pump(tester, refuseB: false);
      await tapCell(tester, 2, 100);
      expect(c.cursor.value!.column, 'b');
      await pump(tester, refuseB: true);
      await key(tester, LogicalKeyboardKey.arrowDown);
      final at = c.cursor.value!;
      expect(at.rowKey, 3, reason: 'Down is dead on b2');
      expect(
        _s3NotB(MzTableVicinity(row: at.row, column: at.column!)),
        isTrue,
        reason: 'the focus rests on a cell canActivate refuses',
      );
    });
  });
  group('mz_table_navigation_reveal_in_frame_test', () {
    late List<FocusNode> nodes;
    late List<ScrollController> sideways;

    setUp(() {
      nodes = [for (var i = 0; i < 2; i++) FocusNode(debugLabel: 'button $i')];
      sideways = [for (var i = 0; i < 2; i++) ScrollController()];
    });
    tearDown(() {
      for (final node in nodes) {
        node.dispose();
      }
      for (final controller in sideways) {
        controller.dispose();
      }
    });

    /// Table [t]: five columns of 150 in 500 wide, a focusable widget in
    /// column d of row 0.
    Widget table(int t, {bool reveal = true}) => SizedBox(
      width: 500,
      height: 200,
      child: MzTable.builder(
        rowCount: 30,
        rowKey: (i) => i,
        horizontalDetails: ScrollableDetails.horizontal(
          controller: sideways[t],
        ),
        columns: [
          for (final id in ['a', 'b', 'c', 'd', 'e'])
            MzColumn(
              id: id,
              width: const MzColumnWidth.fixed(150),
              cellBuilder: (_, cell) => id == 'd' && cell.row == 0
                  ? Focus(focusNode: nodes[t], child: Text('button $t'))
                  : Text('$id${cell.row}'),
            ),
        ],
        // The reveal is a setting of cell navigation.
        navigation: MzTableNavigation.cells(revealFocusedCells: reveal),
      ),
    );

    Future<void> pump(WidgetTester tester, {bool reveal1 = true}) => pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: Column(
          children: [
            table(0),
            table(1, reveal: reveal1),
          ],
        ),
      ),
    );

    testWidgets('the frame the focus comes with shows the cell', (
      tester,
    ) async {
      await pump(tester);
      // Column d spans 450 to 600 of the 500 wide table.
      nodes[0].requestFocus();
      // A frame is due (as after a tap or a key): the focus change applies
      // before it, and the reveal with it, so that frame lays out and paints
      // the cell in view.
      tester.binding.scheduleFrame();
      double? painted;
      tester.binding.addPostFrameCallback((_) => painted = sideways[0].offset);
      await tester.pump();
      expect(nodes[0].hasPrimaryFocus, isTrue);
      expect(painted, 100);
      expect(sideways[1].offset, 0);
    });

    testWidgets('each table reveals its own cells', (tester) async {
      await pump(tester);
      nodes[1].requestFocus();
      await tester.pump();
      expect(sideways[0].offset, 0);
      expect(sideways[1].offset, 100);
    });

    testWidgets('a table with it off does not', (tester) async {
      await pump(tester, reveal1: false);
      nodes[1].requestFocus();
      await tester.pump();
      await tester.pump();
      expect(sideways[1].offset, 0);
      // Turned on, it reveals the next focus.
      await pump(tester);
      nodes[1].unfocus();
      await tester.pump();
      nodes[1].requestFocus();
      await tester.pump();
      expect(sideways[1].offset, 100);
    });
  });
  group('mz_table_navigation_reveal_listener_test', () {
    late List<FocusNode> outside;
    late FocusNode first;
    late FocusNode last;
    late ScrollController sideways;

    setUp(() {
      outside = [for (var i = 0; i < 2; i++) FocusNode(debugLabel: 'out $i')];
      first = FocusNode(debugLabel: 'cell a0');
      last = FocusNode(debugLabel: 'cell e0');
      sideways = ScrollController();
    });
    tearDown(() {
      for (final node in [...outside, first, last]) {
        node.dispose();
      }
      sideways.dispose();
    });

    Widget cell(String id, int row) => switch ((id, row)) {
      ('a', 0) => Focus(focusNode: first, child: const Text('a0')),
      ('e', 0) => Focus(focusNode: last, child: const Text('e0')),
      _ => Text('$id$row'),
    };

    Future<void> pump(WidgetTester tester, {bool reveal = true}) => pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: Column(
          children: [
            for (final node in outside)
              Focus(focusNode: node, child: Text('${node.debugLabel}')),
            SizedBox(
              width: 500,
              height: 200,
              child: MzTable.builder(
                rowCount: 30,
                rowKey: (i) => i,
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: sideways,
                ),
                columns: [
                  for (final id in ['a', 'b', 'c', 'd', 'e'])
                    MzColumn(
                      id: id,
                      width: const MzColumnWidth.fixed(150),
                      cellBuilder: (_, at) => cell(id, at.row),
                    ),
                ],
                // The reveal is a setting of cell navigation.
                navigation: MzTableNavigation.cells(revealFocusedCells: reveal),
              ),
            ),
          ],
        ),
      ),
    );

    /// Whether the app's focus manager calls listeners on a focus change:
    /// the table's, the only one in these tests.
    bool heard() =>
        // ignore: invalid_use_of_protected_member, the test calls it as the class does
        FocusManager.instance.hasListeners;

    testWidgets('focus changes outside the table run none of its code', (
      tester,
    ) async {
      await pump(tester, reveal: false);
      // Flutter 3.50+ may register its own framework FocusManager listener;
      // only assert exact global listener absence when the baseline has none.
      final hadFrameworkListener = heard();
      await pump(tester);
      outside[0].requestFocus();
      await tester.pump();
      outside[1].requestFocus();
      await tester.pump();
      if (!hadFrameworkListener) {
        expect(heard(), isFalse, reason: 'focus outside the table');
      }
      expect(sideways.offset, 0);

      // Focus in the table: its cells reveal as focus moves between them.
      first.requestFocus();
      await tester.pump();
      expect(heard(), isTrue);
      outside[0].requestFocus();
      await tester.pump();
      if (!hadFrameworkListener) {
        expect(heard(), isFalse);
      }
    });

    testWidgets('focus moving between cells still reveals them', (
      tester,
    ) async {
      await pump(tester);
      first.requestFocus();
      await tester.pump();
      expect(sideways.offset, 0);
      // Column e spans 600 to 750 of the 500 wide table.
      last.requestFocus();
      await tester.pump();
      expect(sideways.offset, 250);
      first.requestFocus();
      await tester.pump();
      expect(sideways.offset, 0);
    });

    testWidgets('turned on while focus is in the table, it reveals', (
      tester,
    ) async {
      await pump(tester, reveal: false);
      first.requestFocus();
      await tester.pump();
      await pump(tester);
      last.requestFocus();
      await tester.pump();
      expect(sideways.offset, 250);
    });
  });
  group('mz_table_navigation_reveal_test', () {
    final keys = [for (var i = 0; i < 40; i++) GlobalKey()];
    late ScrollController scroll;

    setUp(() => scroll = ScrollController());
    tearDown(() => scroll.dispose());

    group('in a list', () {
      Future<void> pump(
        WidgetTester tester, {
        required double pinned,
        required bool before,
      }) => tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 100,
              child: CustomScrollView(
                controller: scroll,
                slivers: [
                  // The pinned rows: a sliver pinned before the list, or the
                  // list's own pinned header.
                  if (before)
                    PinnedHeaderSliver(child: SizedBox(height: pinned)),
                  MzSliver.list(
                    children: [
                      if (!before)
                        MzSliverHeader(child: SizedBox(height: pinned)),
                      for (final key in keys) SizedBox(key: key, height: 40),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Rows of 40 in a 100 high viewport.
      for (final before in [false, true]) {
        for (final pinned in [40.0, 80.0]) {
          for (final (from, to, at) in [
            // Revealed at the viewport's end, clear of the pinned rows.
            (0.0, 6, 60.0),
            // Revealed at its top, under them; where they leave less room
            // than the row, its end shows at the viewport's end.
            (1200.0, 26, pinned == 40 ? 40.0 : 60.0),
            (400.0, 9, pinned == 40 ? 40.0 : 60.0),
          ]) {
            testWidgets('$pinned px pinned ${before ? 'before the list' : 'by '
                          'the list'}, scrolled $from, row $to: the row shows '
                'at $at', (tester) async {
              await pump(tester, pinned: pinned, before: before);
              scroll.jumpTo(from);
              await tester.pump();
              _s6Reveal(keys[to]);
              await tester.pump();
              final rect = tester.getRect(find.byKey(keys[to]));
              expect(rect.top, at, reason: '$rect');
              expect(rect.bottom, lessThanOrEqualTo(100));
            });
          }
        }
      }
    });

    group('in a table', () {
      Future<void> pump(WidgetTester tester) => tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 100,
              child: MzTableTheme(
                data: const MzTableThemeData(
                  headerTheme: MzTableRowThemeData(height: 40),
                ),
                child: MzTable.builder(
                  rowCount: keys.length,
                  itemExtent: 40,
                  verticalDetails: ScrollableDetails.vertical(
                    controller: scroll,
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      cellBuilder: (_, cell) =>
                          SizedBox.expand(key: keys[cell.row]),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      // Rows of 40 under a 40 high header in a 100 high viewport.
      for (final (from, to, at) in [
        // Revealed at the viewport's end.
        (0.0, 6, 60.0),
        // Revealed at its top, under the header: clear of it.
        (1200.0, 26, 40.0),
        (400.0, 9, 40.0),
      ]) {
        testWidgets('scrolled $from, row $to: the row shows at $at', (
          tester,
        ) async {
          await pump(tester);
          scroll.jumpTo(from);
          await tester.pump();
          _s6Reveal(keys[to]);
          await tester.pump();
          final rect = tester.getRect(find.byKey(keys[to]));
          expect(rect.top, at, reason: '$rect');
          expect(rect.bottom, lessThanOrEqualTo(100));
        });
      }
    });
  });
  group('mz_table_navigation_reveal_wide_column_test', () {
    late ScrollController sideways;
    setUp(() => sideways = ScrollController());
    tearDown(() => sideways.dispose());

    Future<void> pump(
      WidgetTester tester,
      MzTableController controller,
      TextDirection direction,
    ) => pumpApp(
      tester,
      Align(
        alignment: AlignmentDirectional.topStart,
        child: SizedBox(
          width: 250,
          height: 300,
          child: MzTable.builder(
            rowCount: 30,
            rowKey: (i) => i,
            controller: controller,
            columns: _s7Columns,
            horizontalDetails: ScrollableDetails.horizontal(
              controller: sideways,
            ),
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(onEdit: (_) {}),
          ),
        ),
      ),
      direction: direction,
    );

    for (final direction in TextDirection.values) {
      final rtl = direction == TextDirection.rtl;
      final forward = rtl
          ? LogicalKeyboardKey.arrowLeft
          : LogicalKeyboardKey.arrowRight;
      final back = rtl
          ? LogicalKeyboardKey.arrowRight
          : LogicalKeyboardKey.arrowLeft;
      Rect header(WidgetTester tester, String title) {
        final id = renderRow(
          tester,
          headerRow(),
        ).debugCellTexts.entries.firstWhere((e) => e.value == title).key;
        return textRect(tester, headerRow(), id)!;
      }

      Rect table(WidgetTester tester) => tester.getRect(find.byType(MzTable));

      /// Whether the Name header starts on the body's side of the pinned ID
      /// header, in the reading direction.
      bool startShows(WidgetTester tester) {
        final id = header(tester, 'ID');
        final name = header(tester, 'Name');
        final box = table(tester);
        return rtl
            ? name.right <= box.right - 80 && name.right > id.left - 80
            : name.left >= box.left + 80 && name.left < id.right + 80;
      }

      Future<void> tapId(WidgetTester tester) async {
        final row = tester.getRect(dataRow(0));
        await tester.tapAt(
          Offset(rtl ? row.right - 20 : row.left + 20, row.center.dy),
        );
        await tester.pump();
      }

      for (final how in ['a key', 'an editor']) {
        testWidgets('${direction.name}: $how on a column wider than the body '
            'keeps its start in view', (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          await pump(tester, controller, direction);
          expect(startShows(tester), isTrue);
          final cursor = controller.cursor;
          // A tap on the first row's pinned ID cell focuses it.
          await tapId(tester);
          expect(cursor.value!.column, 'id');
          await tester.sendKeyEvent(forward);
          await tester.pumpAndSettle();
          expect(cursor.value!.column, 'name');
          if (how == 'an editor') {
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
            expect(controller.draft.cell, isNotNull);
          }
          expect(
            startShows(tester),
            isTrue,
            reason: '${header(tester, 'Name')}',
          );
          if (how == 'an editor') return;
          // From the column after it, back onto it: its start again.
          await tester.sendKeyEvent(forward);
          await tester.pumpAndSettle();
          expect(cursor.value!.column, 'c0');
          await tester.sendKeyEvent(back);
          await tester.pumpAndSettle();
          expect(cursor.value!.column, 'name');
          expect(
            startShows(tester),
            isTrue,
            reason: '${header(tester, 'Name')}',
          );
        });
      }

      testWidgets('${direction.name}: a key on an end-aligned column wider '
          'than the body shows its end', (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pump(tester, controller, direction);
        final box = table(tester);
        await tapId(tester);
        final cursor = controller.cursor;
        for (final id in ['name', 'c0', 'c1', 'amount']) {
          await tester.sendKeyEvent(forward);
          await tester.pumpAndSettle();
          expect(cursor.value!.column, id);
        }
        // Its header label sits at its end, at the body's far edge; the
        // body (170 wide) shows its last 170 of 600..900.
        bool endShows() {
          final label = header(tester, 'Amount');
          return (rtl ? label.left - box.left : box.right - label.right).abs() <
              16;
        }

        expect(endShows(), isTrue, reason: '${header(tester, 'Amount')}');
        expect(sideways.offset, 730);
        // From the column after it, back onto it: its end again.
        await tester.sendKeyEvent(forward);
        await tester.pumpAndSettle();
        expect(cursor.value!.column, 'last');
        await tester.sendKeyEvent(back);
        await tester.pumpAndSettle();
        expect(cursor.value!.column, 'amount');
        expect(endShows(), isTrue, reason: '${header(tester, 'Amount')}');
        expect(sideways.offset, 730);
      });
    }
  });
  group('mz_table_navigation_row_places_test', () {
    late MzTableController controller;
    late List<MzCellEditEnd> edits;
    late ValueNotifier<MzSelectedRows> selected;

    setUp(() {
      controller = MzTableController();
      edits = [];
      selected = ValueNotifier(MzSelectedRows.none);
    });
    tearDown(() {
      controller.dispose();
      selected.dispose();
    });

    Widget table(List<int> ids, {bool selects = false}) =>
        ValueListenableBuilder(
          valueListenable: selected,
          builder: (context, rows, _) => MzTable(
            delegate: _s8Places(ids),
            columns: _s8Columns(ids),
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            editing: selects
                ? null
                : MzTableEditing(onEdit: onCommit(edits.add)),
            selection: selects
                ? MzTableSelection.rows(
                    selected: rows,
                    onChanged: (change) =>
                        selected.value = change.applyTo(rows),
                    selectOnTap: null,
                  )
                : null,
          ),
        );

    Object? focusRow() => controller.cursor.value?.rowKey;

    testWidgets('the keys go on from the tapped place', (tester) async {
      await pumpTable(tester, table(List.of(_s8Ids)));
      await _s8Tap(tester, 4);
      // The cursor names the row by its key, its place.
      expect(focusRow(), 'p4');
      await _s8Key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusRow(), 'p5');
      await _s8Key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusRow(), 'p4');
      await _s8Key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusRow(), 'p3');
      // From the first place, Down reaches row 2.
      await _s8Tap(tester, 1);
      expect(focusRow(), 'p1');
      await _s8Key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusRow(), 'p2');
    });

    testWidgets('an edit opens and writes at the place it began', (
      tester,
    ) async {
      await pumpTable(tester, table(List.of(_s8Ids)));
      await _s8Tap(tester, 4);
      await _s8Key(tester, LogicalKeyboardKey.enter);
      expect(controller.cursor.value?.rowKey, 'p4');
      expect(controller.cursor.value?.active, isTrue);
      // One editor, in the row at that place.
      expect(find.byType(EditableText), findsOneWidget);
      expect(
        find.descendant(of: dataRow(4), matching: find.byType(EditableText)),
        findsOneWidget,
      );
      await tester.enterText(find.byType(EditableText), 'new');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      // The row keyed by its place: the row at index 4.
      expect(edits.single.rowKey, 'p4');
      expect(edits.single.row, 4);
      // The focus is back at that place.
      expect(focusRow(), 'p4');
    });

    testWidgets('new rows for the items keep the focus at its place', (
      tester,
    ) async {
      await pumpTable(tester, table(List.of(_s8Ids)));
      await _s8Tap(tester, 4);
      await pumpTable(tester, table(List.of(_s8Ids)));
      expect(focusRow(), 'p4');
      await _s8Key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusRow(), 'p5');
    });

    testWidgets('row selection selects the focused place', (tester) async {
      await pumpTable(tester, table(List.of(_s8Ids), selects: true));
      await _s8Tap(tester, 4);
      await _s8Key(tester, LogicalKeyboardKey.space);
      // Selected by the row key: the place (an app that selects the item
      // selects each of its places' keys).
      expect(selected.value.keys, {'p4'});
      RenderMzTableRow row(int i) => rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).firstWhere((r) => r.index == i);
      expect(row(4).selected, isTrue);
      expect(row(1).selected, isFalse);
      // Shift+Down extends from that place, not from the item's first row.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await _s8Key(tester, LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(selected.value.keys, {'p4', 'p5'});
    });

    // SIZE-8: the pointer is looked up in the table's rows, never by a hit
    // test of the whole view.
    testWidgets('a drag over the rows hit-tests the view only as it starts', (
      tester,
    ) async {
      final counter = _S8HitCounter();
      await pumpTable(
        tester,
        _S8CountHits(
          counter: counter,
          child: MzTable.builder(
            rowCount: 20,
            columns: [
              for (final id in ['a', 'b'])
                MzColumn(
                  id: id,
                  title: id,
                  width: const MzColumnWidth.fixed(100),
                  text: (row) => '$id$row',
                ),
            ],
            selection: const MzTableSelection.cells(),
          ),
        ),
      );
      final start = cellRect(tester, dataRow(2), 'a')!.center;
      final gesture = await tester.startGesture(start);
      for (var i = 0; i < 5; i++) {
        await gesture.moveBy(const Offset(10, 15));
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();
      // The binding's own, as the finger went down.
      expect(counter.hits, 1);
    });
  });
  group('mz_table_navigation_widget_cells_test', () {
    testWidgets('Escape closes the menu of a widget cell, then returns to the '
        'cell', (tester) async {
      final menus = [MenuController(), MenuController()];
      final controller = MzTableController();
      addTearDown(controller.dispose);
      var left = 0;
      await pumpKeys(
        tester,
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () => left++,
          },
          child: MzTable.builder(
            rowCount: 2,
            rowKey: (i) => i,
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            columns: [
              MzColumn(
                id: 'action',
                width: const MzColumnWidth.fixed(120),
                cellBuilder: (_, at) => RawMenuAnchor(
                  controller: menus[at.row],
                  overlayBuilder: (_, _) => const Focus(child: Text('Item')),
                  builder: (_, menu, _) => TextButton(
                    onPressed: menu.open,
                    child: Text('More ${at.row}'),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await key(tester, LogicalKeyboardKey.tab);
      await key(tester, LogicalKeyboardKey.arrowDown);
      final cell = FocusManager.instance.primaryFocus;
      final row = controller.cursor.value!.row;
      await key(tester, LogicalKeyboardKey.enter);
      final button = Focus.of(tester.element(find.text('More $row')));
      expect(button.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.text('Item'))).requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Item'), findsNothing);
      expect(button.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, cell);
      expect(left, 0);
    });

    testWidgets('Enter on a focused widget cell focuses its button, Escape '
        'returns', (tester) async {
      _s9Pressed.clear();
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpKeys(
        tester,
        MzTable.builder(
          rowCount: 2,
          rowKey: (i) => i,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          columns: [
            MzColumn(
              id: 'name',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'Row $i',
            ),
            const MzColumn(
              id: 'action',
              width: MzColumnWidth.fixed(120),
              cellBuilder: _s9Button,
            ),
          ],
        ),
      );
      await key(tester, LogicalKeyboardKey.tab);
      // The first arrow shows the focused cell (row 0's first), the next
      // moves it.
      for (
        var i = 0;
        i < 3 && controller.cursor.value?.column != 'action';
        i++
      ) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(controller.cursor.value!.column, 'action');
      final home = FocusManager.instance.primaryFocus;

      await key(tester, LogicalKeyboardKey.enter);
      final button = Focus.of(tester.element(find.text('Open 0')));
      expect(button.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(_s9Pressed, [0]);

      await key(tester, LogicalKeyboardKey.escape);
      expect(FocusManager.instance.primaryFocus, home);
      expect(controller.cursor.value!.column, 'action');
    });
  });

  group('regressions & coverage', () {
    test('MzTableNavigation diagnostics and navigation event toString', () {
      final nav = MzTableNavigation.cells(
        canActivate: (_) => true,
        focusOnEntry: true,
        header: false,
        focusAfterRows: () => false,
        onCursorChanged: (_) {},
        onCursorPastEnd: (_) {},
        onCellActivate: (_) {},
      );
      expect(nav.rows, isFalse);
      expect(const MzTableNavigation.rows().rows, isTrue);
      final desc = nav.toString();
      expect(desc, contains('has canActivate'));
      expect(desc, contains('header off'));
      expect(desc, contains('has focusAfterRows'));
      expect(desc, contains('has onCursorChanged'));
      expect(desc, contains('has onCursorPastEnd'));
      expect(desc, contains('has onCellActivate'));

      expect(
        const MzCursorChange(
          row: 1,
          rowKey: 'k1',
          column: 'a',
          cause: SelectionChangedCause.tap,
        ).toString(),
        'MzCursorChange(1 (k1), a)',
      );
      expect(
        const MzCursorPastEnd(row: 9, column: 'b').toString(),
        'MzCursorPastEnd(9, b)',
      );
      expect(
        const MzCellActivate(row: 2, rowKey: 'k2', column: 'c').toString(),
        'MzCellActivate(2 (k2), c)',
      );
    });
  });
}
