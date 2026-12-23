import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart'
    show MzRangeSelect, mzShownRanges;
import 'package:mz_table/src/table/mz_table_scope.dart';

import '../support/table_harness.dart';

const _leaves = [MzColumn(id: 'a'), MzColumn(id: 'b'), MzColumn(id: 'c')];

final _s1Columns = [
  for (final id in ['a', 'b', 'c', 'd'])
    MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(100),
      text: (i) => '$id$i',
    ),
];

void main() {
  group('mz_cell_range_test', () {
    group('MzCellRange', () {
      test('its rows in order, whatever way it was dragged', () {
        expect(const MzCellRange(5, 'c', 2, 'a').rows, (2, 5));
        expect(const MzCellRange.cell(3, 'b').rows, (3, 3));
      });

      test('clamps to the rows; none without rows', () {
        const range = MzCellRange(1, 'a', MzCellRange.lastRow, 'c');
        expect(range.clampTo(10), const MzCellRange(1, 'a', 9, 'c'));
        expect(range.clampTo(0), isNull);
        const inside = MzCellRange(1, 'a', 2, 'b');
        expect(inside.clampTo(10), same(inside));
      });

      test('its place among the shown columns', () {
        expect(const MzCellRange(4, 'c', 1, 'a').rectIn(_leaves), (1, 4, 0, 2));
        expect(
          const MzCellRange(0, 'a', 0, 'gone').rectIn(_leaves),
          isNull,
          reason: 'a column the table does not have',
        );
      });

      test('an end on a hidden column keeps its place between its shown '
          'neighbours (audit 7, C7-5)', () {
        const all = [..._leaves, MzColumn(id: 'd')];
        const shown = [MzColumn(id: 'b'), MzColumn(id: 'c'), MzColumn(id: 'd')];
        // a hidden: a1:c2 clamps to b..c.
        expect(const MzCellRange(1, 'a', 2, 'c').rectIn(shown, all), (
          1,
          2,
          0,
          1,
        ));
        expect(const MzCellRange(1, 'd', 2, 'a').rectIn(shown, all), (
          1,
          2,
          0,
          2,
        ));
        // A range of hidden columns alone shows nothing.
        expect(const MzCellRange(1, 'a', 2, 'a').rectIn(shown, all), isNull);
        // Without the app's order a hidden end cannot be placed.
        expect(const MzCellRange(1, 'a', 2, 'c').rectIn(shown), isNull);
      });

      test('withFocus moves the focus end', () {
        expect(
          const MzCellRange.cell(1, 'a').withFocus(3, 'b'),
          const MzCellRange(1, 'a', 3, 'b'),
        );
      });
    });

    group('MzCellRangeController', () {
      late MzCellRangeController ranges;
      late int notes;
      setUp(() {
        ranges = MzCellRangeController();
        notes = 0;
        ranges.addListener(() => notes++);
      });
      tearDown(() => ranges.dispose());

      test('start, extend, add and clear ranges', () {
        ranges
          ..startRange(1, 'a')
          ..extendRange(2, 'b');
        expect(ranges.range, const MzCellRange(1, 'a', 2, 'b'));
        ranges.extendRange(2, 'b');
        expect(notes, 2, reason: 'the same focus notifies nothing');
        ranges.startRange(5, 'c', add: true);
        expect(ranges.ranges, hasLength(2));
        ranges.startRange(0, 'a');
        expect(ranges.ranges, [const MzCellRange.cell(0, 'a')]);
        ranges.clearRanges();
        expect(ranges.isEmpty, isTrue);
      });

      test('setRange replaces them; the same range notifies nothing', () {
        ranges
          ..setRange(const MzCellRange(0, 'a', 1, 'a'))
          ..setRange(const MzCellRange(0, 'a', 1, 'a'));
        expect(notes, 1);
      });

      test('columns and cells by mode', () {
        expect(ranges.selectColumn('a'), isTrue);
        expect(ranges.selectColumn('b'), isTrue);
        expect(ranges.columns, {'a', 'b'});
        expect(ranges.selectColumn('c', mode: MzSelectionMode.single), isTrue);
        expect(ranges.columns, {'c'});
        expect(ranges.selectColumn('a', mode: MzSelectionMode.none), isFalse);
        expect(ranges.selectCell(1, 'a'), isTrue);
        expect(ranges.isCellSelected(1, 'a'), isTrue);
        expect(ranges.selectCell(1, 'a'), isTrue, reason: 'toggles off');
        expect(ranges.isCellSelected(1, 'a'), isFalse);
        ranges.clear();
        expect(ranges.isEmpty, isTrue);
      });

      test('hasSelection tracks ranges, columns, and cells', () {
        expect(ranges.hasSelection, isFalse);

        ranges.startRange(0, 'a');
        expect(ranges.hasSelection, isTrue);
        ranges.clearRanges();
        expect(ranges.hasSelection, isFalse);

        ranges.selectColumn('a');
        expect(ranges.hasSelection, isTrue);
        ranges.selectColumn('a', selected: false);
        expect(ranges.hasSelection, isFalse);

        ranges.selectCell(2, 'b');
        expect(ranges.hasSelection, isTrue);
        ranges.clear();
        expect(ranges.hasSelection, isFalse);
      });

      test('cellCount returns exact de-duplicated count across columns, '
          'ranges, and cells', () {
        const order = ['a', 'b', 'c', 'd'];

        // Empty selection or empty table/columns -> 0.
        expect(ranges.cellCount(rowCount: 10, columnOrder: order), 0);
        ranges.startRange(0, 'a');
        expect(ranges.cellCount(rowCount: 0, columnOrder: order), 0);
        expect(ranges.cellCount(rowCount: -5, columnOrder: order), 0);
        expect(ranges.cellCount(rowCount: 10, columnOrder: const []), 0);

        // Single rectangular range (reversed endpoints).
        ranges.setRange(const MzCellRange(3, 'c', 1, 'a'));
        expect(ranges.cellCount(rowCount: 10, columnOrder: order), 9);

        // Overlapping multi-ranges are de-duplicated.
        ranges
          ..setRange(const MzCellRange(0, 'a', 3, 'b')) // 4x2 = 8
          ..startRange(2, 'b', add: true)
          ..extendRange(5, 'c'); // 4x2 = 8, overlap (2,b),(3,b) = 2 -> 14
        expect(ranges.cellCount(rowCount: 10, columnOrder: order), 14);

        // Whole column subsumes overlapping ranges and cells in that column.
        ranges
          ..selectColumn('b') // 10 rows in 'b'
          ..selectCell(2, 'b') // covered by whole column 'b'
          ..selectCell(1, 'a') // covered by range 0..3 in 'a'
          ..selectCell(9, 'a') // disjoint +1
          ..selectCell(4, 'a') // adjacent to 0..3 -> +1
          ..selectCell(0, 'missing') // unknown column -> ignored
          ..selectCell(-1, 'a') // negative row -> ignored
          ..selectCell(10, 'a'); // past rowCount -> ignored
        // 'a': 0..3 + 4 + 9 = 6; 'b': 10; 'c': 2..5 = 4 -> total 20.
        expect(ranges.cellCount(rowCount: 10, columnOrder: order), 20);

        // Unknown column in whole-column selection or range is ignored.
        ranges
          ..clear()
          ..selectColumn('missing')
          ..setRange(const MzCellRange(0, 'a', 2, 'missing'));
        expect(ranges.cellCount(rowCount: 10, columnOrder: order), 0);

        // Select-all sentinel clamps to large rowCount in O(columns).
        ranges
          ..clear()
          ..setRange(const MzCellRange(0, 'a', MzCellRange.lastRow, 'd'));
        expect(ranges.cellCount(rowCount: 100000, columnOrder: order), 400000);

        // Duplicate column ids in columnOrder are counted once.
        ranges
          ..clear()
          ..selectColumn('a');
        expect(
          ranges.cellCount(rowCount: 5, columnOrder: const ['a', 'a', 'b']),
          5,
        );
      });
    });

    test('mzShownRanges clamps every range and drops none-row tables', () {
      const ranges = [
        MzCellRange(0, 'a', MzCellRange.lastRow, 'b'),
        MzCellRange.cell(3, 'c'),
      ];
      expect(mzShownRanges(ranges, 5), [
        const MzCellRange(0, 'a', 4, 'b'),
        const MzCellRange(3, 'c', 3, 'c'),
      ]);
      expect(mzShownRanges(ranges, 0), isEmpty);
    });

    test('a change names its active range', () {
      const change = MzCellRangeChange(
        ranges: [MzCellRange.cell(1, 'a')],
        widened: [],
        columns: {},
        cause: SelectionChangedCause.keyboard,
      );
      expect(change.range, const MzCellRange.cell(1, 'a'));
    });

    group('MzRangeSelect.move with Shift', () {
      const selection = MzTableSelection.cells();
      late MzCellRangeController ranges;
      setUp(() => ranges = MzCellRangeController());
      tearDown(() => ranges.dispose());
      void move(
        (int, Object) from,
        int row,
        Object column, {
        Set<Object>? hidden,
      }) => MzRangeSelect.move(
        selection,
        ranges,
        row,
        column,
        extend: true,
        from: from,
        shows: (id) => !(hidden?.contains(id) ?? false),
      );

      test("from the range's end it grows the range", () {
        ranges.setRange(const MzCellRange(0, 'a', 1, 'b'));
        move((1, 'b'), 1, 'c');
        expect(ranges.ranges, const [MzCellRange(0, 'a', 1, 'c')]);
      });

      test('from elsewhere it starts a new range there', () {
        ranges.setRange(const MzCellRange(2, 'b', 3, 'c'));
        move((1, 'a'), 1, 'b');
        expect(ranges.ranges, const [MzCellRange(1, 'a', 1, 'b')]);
      });

      test('a range whose column went gives way to a new one', () {
        ranges.setRange(const MzCellRange(0, 'a', 0, 'b'));
        move((0, 'b'), 0, 'c', hidden: {'a'});
        expect(ranges.ranges, const [MzCellRange(0, 'b', 0, 'c')]);
      });
    });
  });
  group('mz_cell_range_merged_test', () {
    late MzTableController controller;
    late List<MzCellRangeChange> changes;
    late List<MzCellClear> clears;
    late List<MzRowTapDetails> secondaries;

    /// b and c merged: in every row, or ([onlyRow]) in that row only.
    Future<void> pump(
      WidgetTester tester, {
      int? onlyRow,
      TextDirection direction = TextDirection.ltr,
      bool fresh = true,
      MzTableContextMenuBuilder? contextMenuBuilder,
    }) async {
      if (fresh) {
        controller = MzTableController();
        addTearDown(controller.dispose);
        changes = [];
        clears = [];
        secondaries = [];
      }
      await pumpTable(
        tester,
        MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: 20,
            rowKey: (i) => i,
            indexOfRowKey: (key) => key as int,
          ),
          columns: _s1Columns,
          controller: controller,
          itemExtent: 40,
          navigation: const MzTableNavigation.cells(),
          mergedCells: MzMergedCells(
            columnSpan: (index, column) =>
                column.id == 'b' && (onlyRow == null || index == onlyRow)
                ? 2
                : 1,
          ),
          clipboard: MzTableClipboard(onClear: clears.add),
          selection: MzTableSelection.cells(onRangeChanged: changes.add),
          gestures: MzTableGestures(
            onRowSecondaryTap: (d) {
              secondaries.add(d);
              return .forwarded;
            },
          ),
          contextMenuBuilder: contextMenuBuilder,
        ),
        size: const Size(400, 400),
        direction: direction,
      );
      await tester.pump();
    }

    /// The ranges as the table shows them.
    List<MzCellRange> shown(WidgetTester tester) =>
        MzTableScope.of(tester.element(dataRow(0))).cursorMarks!.shownRanges;

    /// Whether the cell of [row] in [column] shows selected.
    bool selected(WidgetTester tester, int row, String column) {
      final marks = MzTableScope.of(tester.element(dataRow(row))).cursorMarks!;
      final at = _s1Columns.indexWhere((c) => c.id == column);
      final span = column == 'b' ? 1 : 0;
      final merged = renderRow(tester, dataRow(row)).debugCellRects;
      return marks.isSelected(
        row,
        _s1Columns[at],
        at,
        _s1Columns,
        end: merged[column]?.width == 200 ? at + span : at,
      );
    }

    Offset cell(WidgetTester tester, int row, String column) =>
        cellRect(tester, dataRow(row), column)?.center ??
        // A covered column: its header's place.
        Offset(
          cellRect(tester, headerRow(), column)!.center.dx,
          tester.getCenter(dataRow(row)).dy,
        );

    Future<void> click(WidgetTester tester, Offset at, {int? buttons}) async {
      final gesture = await tester.startGesture(
        at,
        kind: PointerDeviceKind.mouse,
        buttons: buttons ?? kPrimaryButton,
      );
      await gesture.up();
      await tester.pump();
      await tester.pump(kDoubleTapTimeout);
    }

    Future<void> drag(WidgetTester tester, Offset from, Offset to) async {
      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump();
      await gesture.moveTo(to);
      await tester.pump();
      await gesture.up();
      await tester.pump();
    }

    Future<void> shiftKey(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
    }

    testWidgets('a click on the merged cell takes it whole', (tester) async {
      await pump(tester);
      await click(tester, cell(tester, 1, 'c'));
      expect(shown(tester), [const MzCellRange(1, 'b', 1, 'c')]);
      expect(changes.last.ranges, [const MzCellRange(1, 'b', 1, 'b')]);
      expect(changes.last.widened, [const MzCellRange(1, 'b', 1, 'c')]);
    });

    testWidgets('Shift+Right onto the merged cell takes it whole, and a '
        'second passes it to d', (tester) async {
      await pump(tester);
      await click(tester, cell(tester, 1, 'a'));
      expect(shown(tester), [const MzCellRange(1, 'a', 1, 'a')]);
      await shiftKey(tester, LogicalKeyboardKey.arrowRight);
      expect(shown(tester), [const MzCellRange(1, 'a', 1, 'c')]);
      expect(changes.last.ranges, [const MzCellRange(1, 'a', 1, 'b')]);
      expect(changes.last.widened, [const MzCellRange(1, 'a', 1, 'c')]);
      await shiftKey(tester, LogicalKeyboardKey.arrowRight);
      expect(shown(tester), [const MzCellRange(1, 'a', 1, 'd')]);
    });

    testWidgets('Shift+Down from the merged cell keeps both its columns', (
      tester,
    ) async {
      await pump(tester);
      await click(tester, cell(tester, 1, 'b'));
      await shiftKey(tester, LogicalKeyboardKey.arrowDown);
      expect(shown(tester), [const MzCellRange(1, 'b', 2, 'c')]);
    });

    testWidgets('Shift+Left from d takes the merged cell whole', (
      tester,
    ) async {
      await pump(tester);
      await click(tester, cell(tester, 1, 'd'));
      await shiftKey(tester, LogicalKeyboardKey.arrowLeft);
      expect(shown(tester), [const MzCellRange(1, 'd', 1, 'b')]);
      expect(selected(tester, 1, 'b'), isTrue);
    });

    testWidgets('an arrow onto the merged cell selects it whole; Right from '
        'it lands on d, and so does Tab', (tester) async {
      await pump(tester);
      await click(tester, cell(tester, 1, 'a'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(shown(tester), [const MzCellRange(1, 'b', 1, 'c')]);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controller.cursor.value?.column, 'd');
      await click(tester, cell(tester, 1, 'b'));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(controller.cursor.value?.column, 'd');
    });

    // Review list 10 (ruled 2026-11-26), as Excel, Google Sheets and AG
    // Grid: a right click outside the selection selects the clicked cell
    // first (reported as a click's), then the menu opens on it; inside the
    // selection, the selection stays. It names the merged cell, as a click
    // does.
    testWidgets('a right click on the merged cell names the merged cell and '
        'selects it whole', (tester) async {
      await pump(
        tester,
        contextMenuBuilder: (_, _) => const SizedBox.shrink(),
      );
      await click(tester, cell(tester, 6, 'c'), buttons: kSecondaryButton);
      expect(secondaries.single.column, 'b');
      expect(shown(tester), [const MzCellRange(6, 'b', 6, 'c')]);
      expect(changes, hasLength(1));
      expect(controller.cursor.value?.row, 6);
      expect(controller.cursor.value?.column, 'b');
    });

    testWidgets('a right click inside the range keeps it; outside, the '
        'clicked cell becomes the range and the cursor first', (tester) async {
      await pump(
        tester,
        contextMenuBuilder: (_, _) => const SizedBox.shrink(),
      );
      await drag(tester, cell(tester, 1, 'a'), cell(tester, 3, 'd'));
      expect(controller.range.ranges, [const MzCellRange(1, 'a', 3, 'd')]);
      final reported = changes.length;
      final cursor = controller.cursor.value;
      // Inside (the merged cell of row 2 too): nothing changes.
      await click(tester, cell(tester, 2, 'c'), buttons: kSecondaryButton);
      await click(tester, cell(tester, 3, 'a'), buttons: kSecondaryButton);
      expect(secondaries, hasLength(2));
      expect(controller.range.ranges, [const MzCellRange(1, 'a', 3, 'd')]);
      expect(changes, hasLength(reported));
      expect(controller.cursor.value, cursor);
      // Outside: the clicked cell alone, reported, the cursor on it.
      await click(tester, cell(tester, 8, 'd'), buttons: kSecondaryButton);
      expect(secondaries, hasLength(3));
      expect(controller.range.ranges, [const MzCellRange(8, 'd', 8, 'd')]);
      expect(changes, hasLength(reported + 1));
      expect(changes.last.ranges, [const MzCellRange(8, 'd', 8, 'd')]);
      expect(controller.cursor.value?.row, 8);
      expect(controller.cursor.value?.column, 'd');
    });

    testWidgets('code: setRange onto half the merged cell shows it whole, and '
        'the clipboard acts on it whole', (tester) async {
      await pump(tester);
      controller.range.setRange(const MzCellRange(1, 'a', 1, 'b'));
      await tester.pump();
      expect(controller.range.ranges, [const MzCellRange(1, 'a', 1, 'b')]);
      expect(shown(tester), [const MzCellRange(1, 'a', 1, 'c')]);
      expect(selected(tester, 1, 'b'), isTrue);
      expect(selected(tester, 1, 'd'), isFalse);
      // Clearing acts on the range as shown.
      await click(tester, cell(tester, 5, 'a'));
      controller.range.setRange(const MzCellRange(1, 'a', 1, 'b'));
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(clears.single.ranges, [const MzCellRange(1, 'a', 1, 'c')]);
    });

    testWidgets('a merged cell inside the range is selected whole in its row; '
        'a merge that changes shows at once', (tester) async {
      // Only row 2 merges b and c; the drag runs from 1/b to 3/b, so the
      // merged cell is in the middle of the range, not at an edge row.
      await pump(tester, onlyRow: 2);
      await drag(tester, cell(tester, 1, 'b'), cell(tester, 3, 'b'));
      expect(controller.range.ranges, [const MzCellRange(1, 'b', 3, 'b')]);
      // Row 2 widens its own cells as it paints: its merged cell shows
      // selected whole; rows 1 and 3 keep their own columns.
      expect(selected(tester, 2, 'b'), isTrue);
      expect(selected(tester, 1, 'c'), isFalse);
      // The merge moves to an edge row: the range takes it on every row.
      await pump(tester, onlyRow: 3, fresh: false);
      expect(shown(tester), [const MzCellRange(1, 'b', 3, 'c')]);
      expect(selected(tester, 1, 'c'), isTrue);
      await pump(tester, onlyRow: 99, fresh: false);
      expect(shown(tester), [const MzCellRange(1, 'b', 3, 'b')]);
    });

    testWidgets('RTL: a click on the merged cell takes it whole', (
      tester,
    ) async {
      await pump(tester, direction: TextDirection.rtl);
      await click(tester, cell(tester, 1, 'c'));
      final range = shown(tester).single;
      expect({range.anchorColumn, range.focusColumn}, {'b', 'c'});
      await shiftKey(tester, LogicalKeyboardKey.arrowLeft);
      final next = shown(tester).single;
      expect({next.anchorColumn, next.focusColumn}, {'b', 'd'});
    });
  });

  group('regressions & coverage', () {
    test('MzCellRange hashCode, controller clear shrinking, toString, and '
        'tapHeader single-notification replacement', () {
      const r1 = MzCellRange(1, 'a', 2, 'b');
      const r2 = MzCellRange(1, 'a', 2, 'b');
      expect(r1.hashCode, r2.hashCode);

      final ctrl = MzCellRangeController();
      addTearDown(ctrl.dispose);
      for (var i = 0; i < 70; i++) {
        ctrl
          ..startRange(i, 'a', add: true)
          ..selectColumn('c$i')
          ..selectCell(i, 'c$i');
      }
      expect(ctrl.toString(), contains('70 ranges, 70 columns, 70 cells'));
      ctrl.clear();
      expect(ctrl.isEmpty, isTrue);

      // Selection mode edge cases (_apply in single / none).
      ctrl
        ..selectColumn('a')
        ..selectColumn('b');
      expect(
        ctrl.selectColumn('a', selected: true, mode: MzSelectionMode.single),
        isTrue,
      );
      expect(ctrl.columns, {'a'});
      expect(
        ctrl.selectColumn('a', selected: true, mode: MzSelectionMode.single),
        isFalse,
      );
      expect(
        ctrl.selectColumn('z', selected: true, mode: MzSelectionMode.none),
        isFalse,
      );

      // tapHeader in MzSelectionMode.none is a no-op; in multiple mode it
      // replaces 70 selected columns in ONE notification.
      for (var i = 0; i < 70; i++) {
        ctrl.selectColumn('k$i');
      }
      var notifications = 0;
      ctrl.addListener(() => notifications++);
      final changes = <MzCellRangeChange>[];
      MzRangeSelect.tapHeader(
        const MzTableSelection.cells(mode: MzSelectionMode.none),
        ctrl,
        'x',
        10,
        add: false,
      );
      expect(notifications, 0);
      MzRangeSelect.tapHeader(
        MzTableSelection.cells(onRangeChanged: changes.add),
        ctrl,
        'x',
        10,
        add: false,
      );
      expect(notifications, 1);
      expect(ctrl.columns, {'x'});
      expect(changes.single.toString(), contains('MzCellRangeChange('));
      expect(changes.single.toString(), contains('1 columns'));
      final snapshot = changes.single.columns;
      MzRangeSelect.tapHeader(
        MzTableSelection.cells(onRangeChanged: changes.add),
        ctrl,
        'y',
        10,
        add: true,
      );
      expect(ctrl.columns, {'x', 'y'});
      // Previous change's columns is an immutable snapshot, not a live view.
      expect(snapshot, {'x'});
      expect(() => snapshot.add('z'), throwsUnsupportedError);

      // startRange(add: false) on an already-matching single cell is a no-op.
      ctrl.startRange(2, 'a');
      final beforeStart = notifications;
      ctrl.startRange(2, 'a');
      expect(notifications, beforeStart);
    });

    test('tapHeader Ctrl/Cmd toggles and Shift selects contiguous range from '
        'anchor', () {
      final ctrl = MzCellRangeController();
      addTearDown(ctrl.dispose);
      final changes = <MzCellRangeChange>[];
      final sel = MzTableSelection.columns(onRangeChanged: changes.add);
      const order = ['a', 'b', 'c', 'd', 'e'];

      // Plain tap sets anchor to 'b'.
      MzRangeSelect.tapHeader(
        sel,
        ctrl,
        'b',
        5,
        add: false,
        columnOrder: order,
      );
      expect(ctrl.columns, {'b'});

      // Shift+tap 'd' extends contiguous range b..d.
      MzRangeSelect.tapHeader(
        sel,
        ctrl,
        'd',
        5,
        add: false,
        extend: true,
        columnOrder: order,
      );
      expect(ctrl.columns, {'b', 'c', 'd'});

      // Shift+tap 'a' keeps anchor at 'b' and selects a..b.
      MzRangeSelect.tapHeader(
        sel,
        ctrl,
        'a',
        5,
        add: false,
        extend: true,
        columnOrder: order,
      );
      expect(ctrl.columns, {'a', 'b'});

      // Ctrl/Cmd+tap 'e' adds non-contiguous 'e'.
      MzRangeSelect.tapHeader(sel, ctrl, 'e', 5, add: true, columnOrder: order);
      expect(ctrl.columns, {'a', 'b', 'e'});

      // Ctrl/Cmd+tap 'a' toggles 'a' off.
      MzRangeSelect.tapHeader(sel, ctrl, 'a', 5, add: true, columnOrder: order);
      expect(ctrl.columns, {'b', 'e'});
    });

    testWidgets('column header Meta+click toggles and Shift+click selects '
        'contiguous range in widget table', (tester) async {
      final changes = <MzCellRangeChange>[];
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 3,
          rowKey: (i) => i,
          itemExtent: 30,
          columns: _s1Columns,
          selection: MzTableSelection.columns(onRangeChanged: changes.add),
        ),
        size: const Size(500, 300),
      );
      Offset colHeader(String id) => cellRect(tester, headerRow(), id)!.center;

      // Plain click 'a' sets anchor to 'a'.
      await tester.tapAt(colHeader('a'));
      await tester.pump(kDoubleTapTimeout);
      expect(changes.last.columns, {'a'});

      // Shift+click 'c' selects contiguous a..c.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tapAt(colHeader('c'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump(kDoubleTapTimeout);
      expect(changes.last.columns, {'a', 'b', 'c'});

      // Meta+click 'b' toggles 'b' off (leaving a, c).
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.tapAt(colHeader('b'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump(kDoubleTapTimeout);
      expect(changes.last.columns, {'a', 'c'});
    });
  });
}
