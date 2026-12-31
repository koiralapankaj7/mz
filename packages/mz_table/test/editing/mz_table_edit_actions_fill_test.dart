// The cells a fill reads and writes: the rows and columns of an MzCellFill over
// disabled and group rows and columns the user may not select, for each way to
// fill.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/grouped_rows.dart';
import '../support/table_harness.dart';

/// Grouped rows, some disabled, counting how often each is read.
class _Rows extends GroupedRows {
  _Rows(super.entries, {this.disabled = const {}})
    : super(keyOf: (entry) => entry);

  final Set<int> disabled;
  int kindReads = 0;
  int enabledReads = 0;

  @override
  MzTableRowKind rowKindAt(int index) {
    kindReads++;
    return super.rowKindAt(index);
  }

  @override
  bool isRowEnabled(int index) {
    enabledReads++;
    return !disabled.contains(index);
  }
}

void main() {
  late List<MzCellFill> fills;
  late MzTableController controller;

  setUp(() {
    fills = [];
    controller = MzTableController();
  });
  tearDown(() => controller.dispose());

  Future<void> pump(
    WidgetTester tester,
    MzTableDelegate rows, {
    List<MzColumnNode>? columns,
  }) => pumpTable(
    tester,
    MzTable(
      delegate: rows,
      columns: columns ?? editColumns,
      itemExtent: editRowHeight,
      controller: controller,
      navigation: const MzTableNavigation.cells(),
      selection: const MzTableSelection.cells(),
      editing: MzTableEditing(onEdit: (_) {}, onFill: fills.add),
    ),
  );

  Future<void> select(WidgetTester tester, int row, int first, int last) async {
    await tapCell(tester, row, 'a');
    controller.range.setRange(MzCellRange(first, 'a', last, 'a'));
    await tester.pump();
  }

  Future<void> press(
    WidgetTester tester,
    List<LogicalKeyboardKey> held,
    LogicalKeyboardKey key,
  ) async {
    for (final modifier in held) {
      await tester.sendKeyDownEvent(modifier);
    }
    await tester.sendKeyEvent(key);
    for (final modifier in held.reversed) {
      await tester.sendKeyUpEvent(modifier);
    }
    await tester.pump();
  }

  Future<void> fillDown(WidgetTester tester) =>
      press(tester, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyD);

  Future<void> fillRow(WidgetTester tester, {required bool up}) => press(
    tester,
    [LogicalKeyboardKey.altLeft, LogicalKeyboardKey.shiftLeft],
    up ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowDown,
  );

  /// Drags the fill handle of a range ending at row [from] to row [to].
  Future<void> drag(
    WidgetTester tester,
    int from,
    int to, {
    String column = 'a',
  }) async {
    final mouse = await tester.startGesture(
      cellRect(tester, dataRow(from), column)!.bottomRight - const Offset(1, 1),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await mouse.moveTo(cellCenterOf(tester, to, column));
    await tester.pump();
    await mouse.up();
    await tester.pump();
  }

  /// The source rows and the target rows of each report.
  List<List<List<int>>> rowsFilled() => [
    for (final fill in fills) [fill.sourceRows, fill.targetRows],
  ];

  MzTableGroup group(String key) => MzTableGroup(
    key: key,
    columnId: 'a',
    value: key,
    depth: 0,
    count: 3,
    collapsed: false,
  );
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);

  //  0 group, 1 data, 2 disabled, 3 data, 4 group, 5 disabled, 6 data, 7 data
  _Rows grouped() => _Rows(
    [group('g'), 'r1', 'r2', 'r3', group('h'), 'r5', 'r6', 'r7'],
    disabled: {2, 5},
  );

  testWidgets('a drag down skips the disabled and group rows of the source '
      'and of the target', (tester) async {
    await pump(tester, grouped());
    await select(tester, 1, 1, 3);
    await drag(tester, 3, 7);
    expect(rowsFilled(), [
      [
        [1, 3],
        [6, 7],
      ],
    ]);
    expect(fills.single.target, const MzCellRange(1, 'a', 7, 'a'));
    expect(controller.range.ranges.single, fills.single.target);
  }, variant: linux);

  testWidgets('a drag up lists both from the source outward', (tester) async {
    await pump(tester, grouped());
    await select(tester, 6, 6, 7);
    await drag(tester, 7, 1);
    expect(rowsFilled(), [
      [
        [7, 6],
        [3, 1],
      ],
    ]);
    expect(fills.single.target, const MzCellRange(7, 'a', 1, 'a'));
  }, variant: linux);

  testWidgets('Ctrl+D fills from the first enabled row of the range', (
    tester,
  ) async {
    await pump(tester, grouped());
    await select(tester, 1, 2, 7);
    await fillDown(tester);
    expect(rowsFilled(), [
      [
        [3],
        [6, 7],
      ],
    ]);
    expect(fills.single.series, isFalse);
  }, variant: linux);

  testWidgets('Ctrl+D in one row fills from the nearest enabled row above', (
    tester,
  ) async {
    await pump(tester, grouped());
    await select(tester, 6, 6, 6);
    await fillDown(tester);
    expect(rowsFilled(), [
      [
        [3],
        [6],
      ],
    ]);
  }, variant: linux);

  testWidgets('Alt+Shift+Down and Up go on past a disabled row', (
    tester,
  ) async {
    await pump(tester, grouped());
    await select(tester, 1, 1, 1);
    await fillRow(tester, up: false);
    await fillRow(tester, up: false);
    await fillRow(tester, up: false);
    expect(rowsFilled(), [
      [
        [1],
        [3],
      ],
      [
        [1, 3],
        [6],
      ],
      [
        [1, 3, 6],
        [7],
      ],
    ]);

    fills.clear();
    await select(tester, 6, 6, 6);
    await fillRow(tester, up: true);
    await fillRow(tester, up: true);
    expect(rowsFilled(), [
      [
        [6],
        [3],
      ],
      [
        [6, 3],
        [1],
      ],
    ]);
  }, variant: linux);

  for (final (name, fill, target) in [
    ('Ctrl+D', fillDown, const MzCellRange(1, 'a', 3, 'c')),
    (
      'Alt+Shift+Down',
      (WidgetTester tester) => fillRow(tester, up: false),
      const MzCellRange(1, 'a', 4, 'c'),
    ),
    (
      'a drag',
      (WidgetTester tester) => drag(tester, 3, 6, column: 'c'),
      const MzCellRange(1, 'a', 6, 'c'),
    ),
  ]) {
    testWidgets('$name over a column that may not be selected is one report '
        'of the columns beside it', (tester) async {
      await pump(
        tester,
        _Rows([for (var i = 0; i < 8; i++) 'r$i']),
        columns: [
          for (final id in ['a', 'b', 'c'])
            MzColumn(
              id: id,
              title: id,
              width: const MzColumnWidth.fixed(100),
              text: (row) => '$id$row',
              actions: id == 'b' ? const {} : MzColumnAction.defaults,
            ),
        ],
      );
      await tapCell(tester, 1, 'a');
      controller.range.setRange(const MzCellRange(1, 'a', 3, 'c'));
      await tester.pump();
      await fill(tester);
      expect(fills, hasLength(1));
      expect(fills.single.sourceColumns, ['a', 'c']);
      expect(fills.single.targetColumns, ['a', 'c']);
      expect(fills.single.target, target);
    }, variant: linux);
  }

  testWidgets('a fill with no enabled row to read or to write reports '
      'nothing', (tester) async {
    await pump(tester, grouped());
    await select(tester, 3, 3, 3);
    await drag(tester, 3, 5);
    await select(tester, 1, 2, 2);
    await fillRow(tester, up: false);
    expect(fills, isEmpty);
  }, variant: linux);

  testWidgets('a fill over 10,000 rows with every second one disabled is one '
      'report and reads each row a constant number of times', (tester) async {
    const count = 10000;
    final rows = _Rows(
      [for (var i = 0; i < count; i++) i],
      disabled: {for (var i = 1; i < count; i += 2) i},
    );
    await pump(tester, rows);
    await select(tester, 0, 0, count - 1);
    rows
      ..kindReads = 0
      ..enabledReads = 0;
    await fillDown(tester);
    expect(fills, hasLength(1));
    expect(fills.single.targetRows, [for (var i = 2; i < count; i += 2) i]);
    expect(rows.kindReads, lessThan(3 * count));
    expect(rows.enabledReads, lessThan(3 * count));
  }, variant: linux);
}
