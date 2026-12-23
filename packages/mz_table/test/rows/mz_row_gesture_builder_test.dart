import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_gesture_builder.dart';

import '../support/selection_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz row gesture builder', () {
    // Review list 10 (ruled 2026-11-26), with rows: a right click on a
    // selected row keeps the selection and opens the menu on it; on another
    // row it selects that row first, as a click does (reported through
    // onChanged), then the menu opens; a finger's menu hold does the same.
    testWidgets('a right click inside the row selection keeps it; outside, '
        'the clicked row is selected first', (tester) async {
      final rows = AppRows(const MzSelectedRows({1, 2}));
      addTearDown(rows.dispose);
      final menus = <(int, Set<Object?>)>[];
      await pumpTable(
        tester,
        AppRowsBuilder(
          rows: rows,
          builder: (context, selected) => MzTable.builder(
            rowCount: 6,
            rowKey: (i) => i,
            indexOfRowKey: (key) => key as int,
            itemExtent: 30,
            columns: const [MzColumn(id: 'a', width: MzColumnWidth.fixed(100))],
            selection: MzTableSelection.rows(
              selected: selected,
              onChanged: (change) => rows.take(change.applyTo(selected)),
            ),
            contextMenuBuilder: (context, details) {
              menus.add((details.index, {...rows.rows}));
              return const SizedBox();
            },
          ),
        ),
      );
      Future<void> menuOn(int row, {bool finger = false}) async {
        final at = cellRect(tester, dataRow(row), 'a')!.center;
        if (finger) {
          await tester.longPressAt(at);
        } else {
          await tester.tapAt(at, buttons: kSecondaryButton);
        }
        await tester.pumpAndSettle();
        // The open menu's barrier takes the next click: close it first.
        tester.state<MzTableKeysState>(find.byType(MzTableKeys)).closeMenu();
        await tester.pumpAndSettle();
      }

      await menuOn(2);
      expect(rows.rows, {1, 2}, reason: 'inside: kept');
      expect(menus.last.$1, 2);
      expect(menus.last.$2, {1, 2}, reason: 'the menu builds on the kept rows');
      await menuOn(4);
      expect(rows.rows, {4}, reason: 'outside: the clicked row, as a click');
      expect(menus.last.$1, 4);
      expect(menus.last.$2, {4}, reason: 'the menu builds on the new row');
      await menuOn(0, finger: true);
      expect(rows.rows, {0});
      expect(menus.last.$1, 0);
    });

    test("the delegate is the State's actions only", () {
      final actions = _Actions();
      final builder = MzRowGestureBuilder(delegate: actions);
      expect(builder.delegate, same(actions));
      actions
        ..toggleGroup(2)
        ..openColumnMenu('a', Offset.zero);
      expect(actions.calls, ['toggle 2', 'menu a']);
    });

    // Legacy parity (st9a's ports): a header tap selects a selectable column
    // the tap does not sort, Shift adds, a second tap toggles; a column
    // without MzColumnAction.select changes nothing.
    testWidgets('a header tap selects a selectable column the tap does not '
        'sort', (tester) async {
      final log = <MzCellRangeChange>[];
      final sorts = <MzSortChange>[];
      final ids = ['name', 'city', 'age', 'id'];
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: people.length,
          rowKey: (i) => people[i].id,
          columns: [
            for (final (i, id) in ids.indexed)
              MzColumn(
                id: id,
                title: id,
                width: const MzColumnWidth.fixed(100),
                text: (r) => personText(id, people[r]),
                actions: {
                  ...MzColumnAction.defaults.difference({
                    MzColumnAction.select,
                  }),
                  if (i > 0 && i < 3) MzColumnAction.select,
                },
              ),
          ],
          sorting: MzTableSorting(
            sortKeys: const [],
            onSort: sorts.add,
            canSort: (column) => column.id == 'name',
          ),
          selection: MzTableSelection.cells(
            columns: true,
            onRangeChanged: log.add,
          ),
        ),
      );
      final header = tester.getRect(headerRow());
      Future<void> tapColumn(int i) async {
        await tester.tapAt(Offset(i * 100 + 50, header.center.dy));
        await tester.pump(kDoubleTapTimeout);
      }

      await tapColumn(0);
      await tapColumn(1);
      expect(sorts.single.columnId, 'name');
      expect(log.last.columns, {'city'});
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tapColumn(2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(log.last.columns, {'city', 'age'});
      // Alone again, and toggled as Ctrl+Space toggles.
      await tapColumn(1);
      expect(log.last.columns, isEmpty);
      // Not selectable: nothing changes.
      final reports = log.length;
      await tapColumn(3);
      expect(log, hasLength(reports));
      expect(sorts, hasLength(1));
    });

    // Legacy parity (st9a's ports): a click on a table that selects rows
    // gives it the focus with no navigation, so its keys (Ctrl/Cmd+A)
    // follow; a checkbox tap is not the row's.
    testWidgets('a click on a row selection table takes the focus, and its '
        'checkbox taps are not row taps', (tester) async {
      final rows = AppRows();
      addTearDown(rows.dispose);
      final taps = <String>[];
      await pumpTable(
        tester,
        AppRowsBuilder(
          rows: rows,
          builder: (context, selected) => MzTable.builder(
            rowCount: people.length,
            rowKey: (i) => people[i].id,
            columns: personColumns(),
            selection: MzTableSelection.rows(
              selected: selected,
              onChanged: (change) => rows.take(change.applyTo(selected)),
              checkboxColumn: const MzCheckboxColumn(),
            ),
            gestures: MzTableGestures(
              onRowTap: (d) {
                taps.add('row ${d.index}');
                return .forwarded;
              },
              onCellTap: (d) {
                taps.add('cell ${d.index}');
                return .forwarded;
              },
            ),
          ),
        ),
      );
      final row = tester.getRect(dataRow(1));
      // The checkbox column pins first.
      await tester.tapAt(Offset(row.left + 10, row.center.dy));
      await tester.pump(kDoubleTapTimeout);
      expect(rows.rows, {2});
      expect(taps, isEmpty);
      await tester.tapAt(Offset(row.left + 290, row.center.dy));
      await tester.pump(kDoubleTapTimeout);
      expect(taps, ['cell 1', 'row 1']);
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<MzTableKeys>(),
        isNotNull,
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      // Select all: one "all except none" change (audit 7 P7-1).
      expect(rows.value, const MzSelectedRows.allExcept());
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    // st9a: the cursor of the cell or row style under the mouse, chosen as
    // the mouse tracker reads the row's hit (legacy's rows did), not always
    // MouseCursor.defer.
    testWidgets("the mouse shows the cell style's cursor, else the row "
        "style's", (tester) async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: people.length,
          rowKey: (i) => people[i].id,
          columns: personColumns(),
          style: MzTableStyle(
            row: (i) => i == 1
                ? const MzRowStyle(cursor: SystemMouseCursors.click)
                : null,
            cell: (column) => column.id == 'city'
                ? MzCellStyle.from(cursor: SystemMouseCursors.text)
                : null,
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      Future<MouseCursor?> cursorAt(int row, double x) async {
        final rect = tester.getRect(dataRow(row));
        await mouse.moveTo(Offset(rect.left + x, rect.center.dy));
        await tester.pump();
        return RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
      }

      expect(await cursorAt(1, 50), SystemMouseCursors.click);
      expect(await cursorAt(1, 150), SystemMouseCursors.text);
      expect(await cursorAt(0, 150), SystemMouseCursors.text);
      expect(await cursorAt(0, 50), SystemMouseCursors.basic);
    });
  });

  group('hit fuzz', () {
    const rounds = int.fromEnvironment('FUZZ_STEPS', defaultValue: 3);
    const first = int.fromEnvironment('FUZZ_FIRST', defaultValue: 1);
    const seeds = int.fromEnvironment('FUZZ_SEEDS', defaultValue: 200);
    for (var seed = first; seed < first + seeds; seed++) {
      testWidgets('a tap reports the cell under it (seed $seed)', (
        tester,
      ) async {
        await _fuzz(tester, seed, rounds);
      });
    }

    testWidgets(
      'mzBodyViewport clamps when pins exceed width (#84) and sequential tap '
      'callbacks guard against unmount/shrink (#81)',
      (tester) async {
        final plan = MzColumnPlan(const [
          MzColumn(
            id: 'l',
            pin: MzColumnPin.leading,
            width: MzColumnWidth.fixed(200),
          ),
          MzColumn(
            id: 'r',
            pin: MzColumnPin.trailing,
            width: MzColumnWidth.fixed(200),
          ),
        ]);
        final vp = mzBodyViewport(
          const Rect.fromLTWH(0, 0, 300, 100),
          plan,
          rtl: false,
        );
        expect(vp?.width, 0);

        // Sequential callback unmount in onCellTap prevents crashing in
        // onRowTap (#81).
        var mounted = true;
        var rowTaps = 0;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              if (!mounted) return const SizedBox.shrink();
              return MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'r$i',
                  ),
                ],
                gestures: MzTableGestures(
                  onCellTap: (_) {
                    rebuild(() => mounted = false);
                    return .forwarded;
                  },
                  onRowTap: (_) {
                    rowTaps++;
                    return .forwarded;
                  },
                ),
              );
            },
          ),
        );
        await tester.tapAt(
          tester.getTopLeft(dataRow(0)) + const Offset(20, 15),
        );
        await tester.pumpAndSettle();
        expect(mounted, isFalse);
        expect(rowTaps, lessThanOrEqualTo(1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'row tap with focusMode.none requests table focus, and semantics tap '
      'on a cell invokes pressCell',
      (tester) async {
        // 1. Row selection with focusMode: none -> tapping row focuses table.
        final focusNode = FocusNode(debugLabel: 'no-cursor-table');
        addTearDown(focusNode.dispose);
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 3,
            rowKey: (i) => i,
            focusNode: focusNode,
            navigation: const MzTableNavigation.cells(
              focusMode: MzCellFocusMode.none,
            ),
            selection: MzTableSelection.rows(
              selected: MzSelectedRows.none,
              onChanged: (_) {},
            ),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'r$i',
              ),
            ],
          ),
        );
        expect(focusNode.hasFocus, isFalse);
        await tester.tapAt(
          cellRect(tester, dataRow(0), 'a')!.center,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(focusNode.hasFocus, isTrue);

        // Unmount before pumping the second table so the test exercises
        // semantics cell tap cleanly.
        await tester.pumpWidget(const SizedBox.shrink());

        // 2. Semantics tap on a data cell calls cellTapped -> pressCell.
        final sem = tester.ensureSemantics();
        try {
          final ctrl = MzTableController();
          addTearDown(ctrl.dispose);
          await pumpTable(
            tester,
            MzTable.builder(
              controller: ctrl,
              rowCount: 3,
              rowKey: (i) => i,
              navigation: const MzTableNavigation.cells(),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'cell_$i',
                ),
              ],
            ),
          );
          final cellSem = find.semantics.byLabel(RegExp('cell_1'));
          expect(cellSem, findsOneWidget);
          tester.semantics.tap(cellSem);
          await tester.pump();
          expect(ctrl.cursor.value?.row, 1);
        } finally {
          sem.dispose();
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'row selection without navigation wires onPress cleanly on pointer press',
      (tester) async {
        final focus = FocusNode();
        addTearDown(focus.dispose);
        final changes = <MzRowSelectionChange>[];
        await pumpApp(
          tester,
          MzTable.builder(
            rowCount: 3,
            rowKey: (i) => i,
            focusNode: focus,
            selection: MzTableSelection.rows(
              selected: MzSelectedRows.none,
              onChanged: changes.add,
            ),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'r$i',
              ),
            ],
          ),
        );
        await tester.tapAt(tester.getCenter(dataRow(0)));
        await tester.pump();
        expect(changes, isNotEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

/// Every member the delegate has: the State's actions, nothing it reads.
class _Actions implements MzRowGestureBuilderDelegate {
  final List<String> calls = [];

  @override
  final GlobalKey<MzTableKeysState> keys = GlobalKey<MzTableKeysState>();

  @override
  void toggleGroup(int index) => calls.add('toggle $index');

  @override
  bool headerHovers(MzColumn column) => false;

  @override
  void openColumnMenu(Object id, Offset position) => calls.add('menu $id');

  @override
  void openColumnMenuByKey(Object id, Offset fallback) =>
      calls.add('menu key $id');

  @override
  bool get stripsTap => false;

  @override
  bool openStrip(Object id) => false;

  @override
  bool isStrip(Object? id) => false;

  @override
  PointerDownEventListener? rowPickUp(int index) => null;

  @override
  void clearHover(int index) => calls.add('clearHover $index');

  @override
  void selectResizeColumn(Object columnId) => calls.add('resize $columnId');
}

// --- Helpers from mz_row_gesture_builder_hit_fuzz_test.dart ---
const _pins = <MzColumnPin>[
  MzColumnPin.none,
  MzColumnPin.none,
  MzColumnPin.none,
  MzColumnPin.leading,
  MzColumnPin.trailing,
  MzColumnPin.leadingWhenScrolledPast,
  MzColumnPin.trailingWhenScrolledPast,
  MzColumnPin.leadingScrollArea,
  MzColumnPin.trailingScrollArea,
];

/// Jumps [controller] to [fraction] of its extent, if it scrolls.
void _jump(ScrollController controller, double fraction) {
  if (!controller.hasClients) return;
  controller.jumpTo(fraction * controller.position.maxScrollExtent);
}

Future<void> _fuzz(WidgetTester tester, int seed, int rounds) async {
  final random = Random(seed);
  final count = 4 + random.nextInt(8);
  final rtl = random.nextBool();
  final pins = <Object, MzColumnPin>{};
  final columns = [
    for (var i = 0; i < count; i++)
      if (random.nextBool())
        MzColumn(
          id: 'c$i',
          width: MzColumnWidth.fixed(40.0 + random.nextInt(100)),
          pin: pins['c$i'] = _pins[random.nextInt(_pins.length)],
          text: (row) => 'c$i-$row',
        )
      else
        MzColumn(
          id: 'c$i',
          width: MzColumnWidth.fixed(40.0 + random.nextInt(100)),
          pin: pins['c$i'] = _pins[random.nextInt(_pins.length)],
          cellBuilder: (_, cell) => Text('${cell.column}-${cell.row}'),
        ),
  ];
  final body = ScrollController();
  final leading = ScrollController();
  final trailing = ScrollController();
  // The table goes before its controllers, also when a check fails.
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    body.dispose();
    leading.dispose();
    trailing.dispose();
  });
  final taps = <(int, Object?)>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200.0 + random.nextInt(300),
            height: 200,
            child: MzTable.builder(
              rowCount: 3,
              rowKey: (i) => i,
              indexOfRowKey: (key) => key as int,
              columns: columns,
              itemExtent: 30,
              horizontalDetails: ScrollableDetails.horizontal(controller: body),
              leadingAreaDetails: ScrollableDetails.horizontal(
                controller: leading,
              ),
              trailingAreaDetails: ScrollableDetails.horizontal(
                controller: trailing,
              ),
              pinning: MzTablePinning(
                leadingExtent: MzPinExtent.pixels(30.0 + random.nextInt(120)),
                trailingExtent: MzPinExtent.pixels(30.0 + random.nextInt(120)),
              ),
              gestures: MzTableGestures(
                onCellTap: (d) {
                  taps.add((d.index, d.column));
                  return .forwarded;
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
  for (var round = 0; round < rounds; round++) {
    final offset = random.nextInt(600).toDouble();
    if (body.hasClients) {
      body.jumpTo(min(offset, body.position.maxScrollExtent));
    }
    _jump(leading, random.nextDouble());
    _jump(trailing, random.nextDouble());
    await tester.pump();
    final reason =
        'seed $seed, ${rtl ? 'rtl' : 'ltr'}, offset $offset, '
        'pins ${[for (final c in columns) '${c.id}:${pins[c.id]}']}';
    for (final row in const [0, 1, 2]) {
      final box = rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).firstWhere((r) => r.index == row);
      final rowRect = box.localToGlobal(Offset.zero) & box.size;
      final origin = box.localToGlobal(Offset.zero);
      final cells = <Object, Rect>{
        for (final column in columns)
          if (box.cellRectOf(column.id) case final rect?)
            column.id: rect.shift(origin).intersect(rowRect),
      };
      // The cells over the scrolled ones, as they paint.
      final over = {
        for (final MapEntry(:key, :value) in cells.entries)
          if (pins[key] != MzColumnPin.none) key: value,
      };
      for (final MapEntry(key: id, value: rect) in cells.entries) {
        if (rect.width < 2 || rect.height < 2) continue;
        final point = rect.center;
        if (!rowRect.contains(point)) continue;
        final covering = [
          for (final MapEntry(:key, :value) in over.entries)
            if (key != id && value.contains(point)) key,
        ];
        // Overlapping pinned cells: which one paints on top is not checked.
        if (covering.isNotEmpty) continue;
        taps.clear();
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 400));
        expect(taps, [
          (row, id),
        ], reason: 'tap $id of row $row at $point; $reason; $cells');
      }
    }
  }
}
