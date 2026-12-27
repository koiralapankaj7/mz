import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/clipboard_harness.dart';
import '../support/edit_harness.dart';
import '../support/grouped_rows.dart';
import '../support/keys_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

/// Answers `Clipboard.getData` with [text] once [gate] completes.
void _s2Clipboard(WidgetTester tester, Future<void> gate, String text) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method != 'Clipboard.getData') return null;
      await gate;
      return {'text': text};
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
}

Future<void> _s2CtrlV(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

class _S2Host extends StatefulWidget {
  const _S2Host({required this.versioned, required this.pastes});
  final bool versioned;
  final List<MzCellPaste> pastes;
  @override
  State<_S2Host> createState() => _S2HostState();
}

class _S2HostState extends State<_S2Host> {
  int tick = 0;
  List<String> rows = [for (var i = 0; i < 10; i++) 'k$i'];

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text('tick $tick'),
      Expanded(
        child: MzTable.builder(
          rowCount: rows.length,
          rowKey: (i) => rows[i],
          dataVersion: widget.versioned ? 1 : null,
          itemExtent: 30,
          columns: [
            for (final id in ['a', 'b'])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(100),
                text: (i) => '$id${rows[i]}',
              ),
          ],
          navigation: const MzTableNavigation.cells(),
          selection: MzTableSelection.cells(onRangeChanged: (_) {}),
          clipboard: MzTableClipboard(onPaste: widget.pastes.add),
        ),
      ),
    ],
  );
}

final List<MzColumnNode> _s4Columns = clipColumns();

void main() {
  group('mz_table_clipboard_actions_test', () {
    late KeysHarness h;

    setUp(() => h = KeysHarness());
    tearDown(() => h.dispose());

    testWidgets('Ctrl+C copies the range as tab separated text', (
      tester,
    ) async {
      await h.pump(tester);
      await h.tap(tester, 0, 0);
      await h.chord(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowDown,
      );
      await h.chord(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowRight,
      );
      await h.chord(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyC,
      );
      await tester.pump();
      expect(h.clip.text, 'a0\tb0\na1\tb1');
    });

    testWidgets(
      'Ctrl+C copies what a rich text column shows, not row numbers',
      (tester) async {
        // One cell-text reader for paint, copy, fit and tooltips (mzCellText):
        // a column that shows only rich text copies it. A row-number column is
        // a feature column (as legacy's mzIsFeatureColumn): a copy leaves it
        // out.
        await h.pump(
          tester,
          columns: [
            MzColumn.rowNumber(
              id: 'b',
              width: const MzColumnWidth.fixed(100),
              pin: MzColumnPin.none,
            ),
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              richText: (row) => TextSpan(
                text: 'rich',
                children: [TextSpan(text: '$row')],
              ),
            ),
          ],
        );
        await h.tap(tester, 2, 0);
        await h.chord(
          tester,
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.arrowRight,
        );
        await h.chord(
          tester,
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.keyC,
        );
        await tester.pump();
        expect(h.clip.text, 'rich2');
      },
    );

    testWidgets('Ctrl+Shift+C copies with the column titles', (tester) async {
      await h.pump(tester);
      await h.tap(tester, 3, 1);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(h.clip.text, 'B\nb3');
    });

    testWidgets('a cut h.reports once the clipboard holds the cells', (
      tester,
    ) async {
      await h.pump(tester);
      await h.tap(tester, 2, 2);
      await h.chord(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyX,
      );
      await tester.pump();
      expect(h.clip.text, 'c2');
      final cut = h.reports.single as MzCellCut;
      expect(cut.ranges.single, const MzCellRange(2, 'c', 2, 'c'));
      expect(cut.grid, [
        ['c2'],
      ]);
    });

    testWidgets('Delete clears the selected cells, by runs', (tester) async {
      await h.pump(tester);
      await h.tap(tester, 0, 0);
      await h.chord(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowDown,
      );
      await h.keys(tester, [LogicalKeyboardKey.delete]);
      final clear = h.reports.single as MzCellClear;
      expect(clear.ranges.single, const MzCellRange(0, 'a', 1, 'a'));
    });

    testWidgets('a single value pasted fills the range', (tester) async {
      await h.pump(tester);
      h.clip.text = 'x';
      await h.tap(tester, 0, 0);
      await h.chord(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowDown,
      );
      await h.chord(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowRight,
      );
      await h.chord(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyV,
      );
      await tester.pump();
      final paste = h.reports.single as MzCellPaste;
      expect(paste.row, 0);
      expect(paste.rowKey, 'k0');
      expect(paste.column, 'a');
      expect(paste.values, [
        ['x', 'x'],
        ['x', 'x'],
      ]);
    });

    testWidgets(
      'a block pastes once from the top-left, the range grows to it',
      (tester) async {
        await h.pump(tester);
        h.clip.text = '1\t2\n3\t4\n5\t6';
        await h.tap(tester, 4, 1);
        await h.chord(
          tester,
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.keyV,
        );
        await tester.pump();
        final paste = h.reports.single as MzCellPaste;
        expect(paste.values, [
          ['1', '2'],
          ['3', '4'],
          ['5', '6'],
        ]);
        expect(h.controller.range.range, const MzCellRange(4, 'b', 6, 'c'));
      },
    );

    testWidgets('without onPaste nothing pastes; without a clipboard the '
        'key goes on', (tester) async {
      final above = <Intent>[];
      await h.pump(
        tester,
        clipboard: false,
        outer: {
          MzCopyIntent: CallbackAction<MzCopyIntent>(onInvoke: above.add),
        },
      );
      await h.tap(tester, 0, 0);
      await h.chord(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyC,
      );
      // An Actions above the table overrides the built-in copy.
      expect(above, hasLength(1));
      expect(h.clip.sets, 0);
    });
  });
  group('mz_table_clipboard_actions_range_keys_test', () {
    late TestClipboard clipboard;
    late List<MzCellPaste> pastes;
    late List<MzCellFill> fills;
    late List<MzCellRange> clears;
    late List<MzCellRange> cuts;
    late List<MzCellEditEvent> writes;
    late StateSetter rebuild;
    late List<MzColumn> columns;

    setUp(() {
      pastes = [];
      fills = [];
      clears = [];
      cuts = [];
      writes = [];
    });

    Future<MzTableController> pump(
      WidgetTester tester, {
      bool range = true,
      bool handlePaste = true,
      bool handleCut = true,
      bool checkbox = false,
      MzTableDelegate? data,
      MzSelectedRows? selectedRows,
    }) async {
      clipboard = TestClipboard()
        ..text = 'x'
        ..install(tester);
      columns = [
        for (final id in ['a', 'b', 'c'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(90),
            text: (i) => '$id$i',
            editor: textEditor,
          ),
      ];
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final cells = MzTableSelection.cells(range: range);
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            final table = MzTable(
              delegate:
                  data ??
                  MzTableBuilderDelegate(
                    rowCount: 10,
                    rowKey: (i) => i,
                    indexOfRowKey: (key) => key as int,
                  ),
              controller: controller,
              grouping: data == null
                  ? null
                  : MzTableGrouping(onExpansionChanged: (_) {}),
              columns: columns,
              itemExtent: 30,
              editing: MzTableEditing(onEdit: writes.add, onFill: fills.add),
              navigation: const MzTableNavigation.cells(),
              clipboard: !range
                  ? null
                  : MzTableClipboard(
                      onPaste: handlePaste ? pastes.add : null,
                      onClear: handleCut
                          ? (event) => clears.addAll(event.ranges)
                          : null,
                      onCut: handleCut
                          ? (event) => cuts.addAll(event.ranges)
                          : null,
                    ),
              // The checkbox column comes with a row selection; the keys of
              // a table with one act on the rows.
              selection: selectedRows == null && !checkbox
                  ? cells
                  : MzTableSelection.rows(
                      selected: selectedRows ?? MzSelectedRows.none,
                      onChanged: (_) {},
                      checkboxColumn: checkbox
                          ? const MzCheckboxColumn()
                          : null,
                      cells: cells,
                    ),
            );
            return table;
          },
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
      return controller;
    }

    void setColumns(bool Function(MzColumn column) off, {bool hide = false}) =>
        rebuild(
          () => columns = [
            for (final c in columns)
              if (!off(c))
                c
              else if (hide)
                c.copyWith(hidden: true)
              else
                c.copyWith(minimized: true),
          ],
        );

    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool shift = false,
      bool control = false,
      int times = 1,
    }) async {
      for (var i = 0; i < times; i++) {
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        if (control) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        }
        await tester.sendKeyEvent(key);
        if (control) {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        }
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
      }
    }

    const down = LogicalKeyboardKey.arrowDown;
    (MzCellRange, MzCellRange) fill(MzCellFill f) => (f.source, f.target);

    final linux = TargetPlatformVariant.only(TargetPlatform.linux);

    testWidgets('control: Shift+arrows copy and paste the range', (
      tester,
    ) async {
      await pump(tester);
      await press(tester, down, shift: true);
      await press(tester, LogicalKeyboardKey.keyC, control: true);
      expect(clipboard.text, 'b1\nb2');
      await press(tester, LogicalKeyboardKey.keyV, control: true);
      expect(pastes.single.row, 1);
      expect(pastes.single.column, 'b');
    }, variant: linux);

    testWidgets('a plain arrow collapses the range to the cursor cell', (
      tester,
    ) async {
      final controller = await pump(tester);
      await press(tester, down, shift: true);
      expect(controller.range.ranges, const [MzCellRange(1, 'b', 2, 'b')]);
      await press(tester, down, times: 4);
      expect(controller.cursor.value?.row, 6);
      expect(controller.range.ranges, const [MzCellRange(6, 'b', 6, 'b')]);
      // Ctrl+click ranges collapse too.
      controller.range
        ..startRange(0, 'a')
        ..startRange(3, 'c', add: true);
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.range.ranges, const [MzCellRange(6, 'c', 6, 'c')]);
    }, variant: linux);

    testWidgets('a mouse range collapses on a plain arrow', (tester) async {
      final controller = await pump(tester);
      Offset cell(int row, int column) {
        final rect = tester.getRect(dataRow(row));
        return Offset(rect.left + column * 90 + 45, rect.center.dy);
      }

      final gesture = await tester.startGesture(
        cell(3, 0),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(cell(4, 1));
      await tester.pump();
      await gesture.moveTo(cell(5, 1));
      await tester.pump();
      await gesture.up();
      await tester.pump(kDoubleTapTimeout);
      expect(controller.range.ranges, const [MzCellRange(3, 'a', 5, 'b')]);
      await press(tester, down);
      final at = controller.cursor.value!;
      expect(
        controller.range.ranges.single,
        MzCellRange.cell(at.row, at.column!),
      );
    }, variant: linux);

    testWidgets('Ctrl+V after plain arrows pastes at the cursor cell', (
      tester,
    ) async {
      await pump(tester);
      await press(tester, down, shift: true);
      await press(tester, down, times: 4);
      await press(tester, LogicalKeyboardKey.keyV, control: true);
      expect(pastes.single.row, 6);
      expect(pastes.single.column, 'b');
    }, variant: linux);

    testWidgets('Ctrl+C after plain arrows copies the cursor cell', (
      tester,
    ) async {
      await pump(tester);
      await press(tester, down, shift: true);
      await press(tester, down, times: 4);
      await press(tester, LogicalKeyboardKey.keyC, control: true);
      expect(clipboard.text, 'b6');
    }, variant: linux);

    testWidgets('Ctrl+D after plain arrows fills the cursor cell from above', (
      tester,
    ) async {
      await pump(tester);
      await press(tester, down, shift: true);
      await press(tester, down, times: 4);
      await press(tester, LogicalKeyboardKey.keyD, control: true);
      expect(fill(fills.single), (
        const MzCellRange(5, 'b', 5, 'b'),
        const MzCellRange(5, 'b', 6, 'b'),
      ));
    }, variant: linux);

    group('with no range', () {
      testWidgets('Ctrl+C copies the cursor cell', (tester) async {
        final controller = await pump(tester);
        expect(controller.range.ranges, isEmpty);
        await press(tester, LogicalKeyboardKey.keyC, control: true);
        expect(clipboard.text, 'b1');
      }, variant: linux);

      testWidgets('without onPaste Ctrl+V writes nothing', (tester) async {
        await pump(tester, handlePaste: false);
        await press(tester, LogicalKeyboardKey.keyV, control: true);
        expect(writes, isEmpty);
        expect(pastes, isEmpty);
      }, variant: linux);

      testWidgets('Ctrl+D, Delete and Ctrl+X act on the cursor cell', (
        tester,
      ) async {
        await pump(tester);
        await press(tester, LogicalKeyboardKey.keyD, control: true);
        expect(fill(fills.single), (
          const MzCellRange(0, 'b', 0, 'b'),
          const MzCellRange(0, 'b', 1, 'b'),
        ));
        await press(tester, LogicalKeyboardKey.delete);
        expect(clears, const [MzCellRange(1, 'b', 1, 'b')]);
        await press(tester, LogicalKeyboardKey.keyX, control: true);
        expect(cuts, const [MzCellRange(1, 'b', 1, 'b')]);
        expect(clipboard.text, 'b1');
      }, variant: linux);

      testWidgets('without onCut or onClear, Ctrl+X only copies', (
        tester,
      ) async {
        await pump(tester, handleCut: false);
        await press(tester, LogicalKeyboardKey.keyX, control: true);
        expect(clipboard.text, 'b1');
        await press(tester, down, shift: true);
        await press(tester, LogicalKeyboardKey.keyX, control: true);
        expect(clipboard.text, 'b1\nb2');
        expect(writes, isEmpty);
      }, variant: linux);

      testWidgets('selected rows are copied before the cursor cell', (
        tester,
      ) async {
        await pump(tester, selectedRows: const MzSelectedRows({4}));
        await press(tester, LogicalKeyboardKey.keyC, control: true);
        expect(clipboard.text, 'a4\tb4\tc4');
      }, variant: linux);

      // Rewritten, for review: legacy copied the cell beside the checkbox
      // ('a2'), while its Delete there cleared nothing
      // (`clipboard/mz_table_clipboard_test.dart`); the table acts on
      // the checkbox cell, which holds no data, for both.
      testWidgets('a copy on the checkbox cell copies nothing', (tester) async {
        final controller = await pump(tester, checkbox: true);
        controller.cursor.focusCell(2, 'select');
        await tester.pump();
        await press(tester, LogicalKeyboardKey.keyC, control: true);
        expect(clipboard.text, 'x');
      }, variant: linux);

      // With no data column after it, a range takes the one before it; with
      // none at all, Shift+arrow makes no range (never one of checkboxes).
      testWidgets('Shift+arrow from the checkbox column never ranges over '
          'it', (tester) async {
        final controller = await pump(tester, checkbox: true);
        setColumns((c) => c.id != 'a');
        await tester.pump();
        controller.cursor.focusCell(2, 'select');
        await tester.pump();
        await press(tester, down, shift: true);
        expect(
          controller.range.ranges.single,
          const MzCellRange(2, 'a', 3, 'a'),
        );
        setColumns((c) => c.id == 'a');
        controller.range.clear();
        await tester.pump();
        controller.cursor.focusCell(5, 'select');
        await tester.pump();
        await press(tester, down, shift: true);
        expect(controller.range.ranges, isEmpty);
      }, variant: linux);

      testWidgets('a plain arrow on the checkbox column leaves the range', (
        tester,
      ) async {
        final controller = await pump(tester, checkbox: true);
        await press(tester, down, shift: true);
        final ranges = controller.range.ranges;
        expect(ranges, isNotEmpty);
        controller.cursor.focusCell(4, 'select');
        await tester.pump();
        await press(tester, down);
        expect(controller.range.ranges, ranges);
      }, variant: linux);

      testWidgets('each plain arrow selects the cell it lands on', (
        tester,
      ) async {
        final controller = await pump(tester);
        var changes = 0;
        controller.range.addListener(() => changes++);
        await press(tester, down, times: 3);
        expect(controller.range.ranges, [const MzCellRange(4, 'b', 4, 'b')]);
        expect(changes, 3);
      }, variant: linux);
    });

    testWidgets('with a range hidden from view the keys take no other cell', (
      tester,
    ) async {
      final controller = await pump(tester);
      controller.range
        ..startRange(3, 'c')
        ..extendRange(4, 'c');
      setColumns((c) => c.id == 'c', hide: true);
      await tester.pump();
      await press(tester, LogicalKeyboardKey.delete);
      await press(tester, LogicalKeyboardKey.keyX, control: true);
      expect(clears, isEmpty);
      expect(cuts, isEmpty);
      expect(clipboard.text, 'x', reason: 'nothing copied');
      // The range stays, to show again with its column.
      expect(controller.range.ranges, [const MzCellRange(3, 'c', 4, 'c')]);
    }, variant: linux);

    testWidgets('a move onto a group row leaves the ranges', (tester) async {
      final controller = await pump(
        tester,
        data: GroupedRows([
          0,
          1,
          const MzTableGroup(
            key: 'g',
            columnId: 'a',
            value: 'g',
            depth: 0,
            count: 2,
            collapsed: false,
          ),
          2,
          3,
        ], keyOf: (e) => e is MzTableGroup ? e.key : e),
      );
      await press(tester, down, shift: true);
      await press(tester, LogicalKeyboardKey.arrowUp, shift: true);
      expect(controller.range.ranges, [const MzCellRange(1, 'b', 1, 'b')]);
      await press(tester, down);
      expect(controller.cursor.value?.row, 2);
      expect(controller.range.ranges, [const MzCellRange(1, 'b', 1, 'b')]);
      clipboard.text = null;
      await press(tester, LogicalKeyboardKey.keyC, control: true);
      expect(clipboard.text, isNull);
    }, variant: linux);

    testWidgets('without range selection the keys select one cell', (
      tester,
    ) async {
      final controller = await pump(tester, range: false);
      controller.range.startRange(0, 'a');
      for (final shift in [false, true]) {
        await press(tester, down, shift: shift);
        final row = shift ? 3 : 2;
        expect(controller.range.ranges, [MzCellRange.cell(row, 'b')]);
      }
      await press(tester, LogicalKeyboardKey.keyC, control: true);
      expect(clipboard.text, 'x', reason: 'the table has no clipboard');
    }, variant: linux);
  });
  group('mz_table_clipboard_actions_rebuild_test', () {
    Future<_S2HostState> pasteAtRow2(
      WidgetTester tester, {
      required bool versioned,
      required List<MzCellPaste> pastes,
      required Future<void> gate,
    }) async {
      _s2Clipboard(tester, gate, 'x');
      await pumpApp(tester, _S2Host(versioned: versioned, pastes: pastes));
      final row = rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).firstWhere((r) => r.index == 2);
      await tester.tapAt(row.localToGlobal(const Offset(50, 15)));
      await tester.pump();
      await _s2CtrlV(tester);
      return tester.state<_S2HostState>(find.byType(_S2Host));
    }

    for (final versioned in [false, true]) {
      testWidgets('Ctrl+V survives a parent rebuild while the clipboard '
          'answers (dataVersion: $versioned)', (tester) async {
        final gate = Completer<void>();
        final pastes = <MzCellPaste>[];
        final host = await pasteAtRow2(
          tester,
          versioned: versioned,
          pastes: pastes,
          gate: gate.future,
        );
        // The app's clock ticks while the clipboard answers.
        // ignore: invalid_use_of_protected_member
        host.setState(() => host.tick++);
        await tester.pump();
        gate.complete();
        await tester.pump();
        expect(pastes, hasLength(1), reason: 'the paste was dropped');
        expect(pastes.single.rowKey, 'k2');
        expect(pastes.single.row, 2);
      });
    }

    testWidgets('Ctrl+V goes to its row where the rows moved it meanwhile', (
      tester,
    ) async {
      final gate = Completer<void>();
      final pastes = <MzCellPaste>[];
      final host = await pasteAtRow2(
        tester,
        versioned: false,
        pastes: pastes,
        gate: gate.future,
      );
      // ignore: invalid_use_of_protected_member, the test calls it as the class does
      host.setState(() => host.rows = host.rows.reversed.toList());
      await tester.pump();
      gate.complete();
      await tester.pump();
      expect(pastes, hasLength(1));
      expect(pastes.single.rowKey, 'k2');
      expect(pastes.single.row, 7);
    });

    testWidgets('Ctrl+V into a row removed meanwhile pastes nothing', (
      tester,
    ) async {
      final gate = Completer<void>();
      final pastes = <MzCellPaste>[];
      final host = await pasteAtRow2(
        tester,
        versioned: false,
        pastes: pastes,
        gate: gate.future,
      );
      // ignore: invalid_use_of_protected_member, the test calls it as the class does
      host.setState(() => host.rows = [...host.rows]..remove('k2'));
      await tester.pump();
      gate.complete();
      await tester.pump();
      expect(pastes, isEmpty, reason: 'its row is gone: never another row');
    });

    testWidgets('Ctrl+V survives a new builder delegate each build, with '
        'the app controller', (tester) async {
      final pastes = <MzCellPaste>[];
      final controller = MzTableController();
      addTearDown(controller.dispose);
      late StateSetter rebuild;
      var tick = 0;
      final gate = Completer<void>();
      _s2Clipboard(tester, gate.future, 'pasted');
      final columns = [
        for (final id in ['a', 'b'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(100),
            text: (i) => '$id$i',
          ),
      ];
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return Column(
              children: [
                Text('clock $tick'),
                Expanded(
                  child: MzTable(
                    delegate: MzTableBuilderDelegate(
                      rowCount: 10,
                      rowKey: (i) => i,
                    ),
                    controller: controller,
                    columns: columns,
                    itemExtent: 30,
                    editing: MzTableEditing(onEdit: (_) {}),
                    navigation: const MzTableNavigation.cells(),
                    selection: const MzTableSelection.cells(),
                    clipboard: MzTableClipboard(onPaste: pastes.add),
                  ),
                ),
              ],
            );
          },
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
      await _s2CtrlV(tester);
      rebuild(() => tick++);
      await tester.pump();
      gate.complete();
      await tester.pump();
      expect(pastes, hasLength(1), reason: 'the paste was silently dropped');
      expect(pastes.single.column, 'b');
      expect(pastes.single.values, [
        ['pasted'],
      ]);
    });
  });
  group('mz_table_clipboard_actions_select_all_test', () {
    testWidgets('Delete with every row selected reads O(visible) rows', (
      tester,
    ) async {
      const count = 100000;
      var reads = 0;
      final clears = <MzCellClear>[];
      await pumpApp(
        tester,
        MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: count,
            rowKey: (i) {
              reads++;
              return i;
            },
            indexOfRowKey: (key) => key as int,
          ),
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'a$i',
            ),
          ],
          itemExtent: 30,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.rows(
            selected: MzSelectedRows.allExcept(),
          ),
          clipboard: MzTableClipboard(onClear: clears.add),
        ),
      );
      tester
          .widget<Focus>(
            find.byWidgetPredicate(
              (w) => w is Focus && w.focusNode?.debugLabel == 'MzTable',
            ),
          )
          .focusNode!
          .requestFocus();
      await tester.pump();
      reads = 0;
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(clears, hasLength(1));
      expect(clears.single.ranges, [const MzCellRange(0, 'a', count - 1, 'a')]);
      expect(
        reads,
        lessThan(1000),
        reason: 'Delete over all rows read $reads row keys of $count rows',
      );
    });

    testWidgets('Delete with all but some rows selected leaves those out', (
      tester,
    ) async {
      final clears = <MzCellClear>[];
      await pumpApp(
        tester,
        MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: 10,
            rowKey: (i) => i,
            indexOfRowKey: (key) => key as int,
          ),
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'a$i',
            ),
          ],
          itemExtent: 30,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.rows(
            selected: MzSelectedRows.allExcept({0, 4, 5, 9}),
          ),
          clipboard: MzTableClipboard(onClear: clears.add),
        ),
      );
      tester
          .widget<Focus>(
            find.byWidgetPredicate(
              (w) => w is Focus && w.focusNode?.debugLabel == 'MzTable',
            ),
          )
          .focusNode!
          .requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(clears.single.ranges, [
        const MzCellRange(1, 'a', 3, 'a'),
        const MzCellRange(6, 'a', 8, 'a'),
      ]);
    });
  });
  group('mz_table_clipboard_keys_test', () {
    late TestClipboard clip;
    late List<MzCellPaste> pastes;
    late List<MzCellRange> cuts;
    late List<MzCellRange> clears;

    setUp(() {
      clip = TestClipboard();
      pastes = [];
      cuts = [];
      clears = [];
    });

    Widget table({
      MzTableSelection? selection = const MzTableSelection.cells(),
      bool copyHeaders = false,
      bool withCut = true,
    }) => MzTable.builder(
      rowCount: 10,
      // Row selection follows rows by key: the rows are keyed by index.
      rowKey: (i) => i,
      columns: _s4Columns,
      itemExtent: 30,
      navigation: const MzTableNavigation.cells(),
      selection: selection,
      clipboard: MzTableClipboard(
        copyHeaders: copyHeaders,
        onPaste: pastes.add,
        onCut: withCut ? (event) => cuts.addAll(event.ranges) : null,
        onClear: (event) => clears.addAll(event.ranges),
      ),
    );

    final linux = TargetPlatformVariant.only(TargetPlatform.linux);

    testWidgets('Ctrl+C copies the range as TSV', (tester) async {
      clip.install(tester);
      await pumpTable(tester, table());
      await selectRange(tester);
      await command(tester, LogicalKeyboardKey.keyC);
      expect(clip.text, 'r1 c0\tr1 c1\nr2 c0\tr2 c1');
    }, variant: linux);

    testWidgets('Ctrl+Shift+C copies the column titles too', (tester) async {
      clip.install(tester);
      await pumpTable(tester, table());
      await selectRange(tester);
      await command(tester, LogicalKeyboardKey.keyC, shift: true);
      expect(clip.text, 'C0\tC1\nr1 c0\tr1 c1\nr2 c0\tr2 c1');
    }, variant: linux);

    testWidgets('copyHeaders puts the titles on a plain copy', (tester) async {
      clip.install(tester);
      await pumpTable(tester, table(copyHeaders: true));
      await clipTap(tester, 3, 2);
      await command(tester, LogicalKeyboardKey.keyC);
      expect(clip.text, 'C2\nr3 c2');
    }, variant: linux);

    testWidgets('without a range Ctrl+C copies the focused cell', (
      tester,
    ) async {
      clip.install(tester);
      await pumpTable(tester, table(selection: null));
      await clipTap(tester, 4, 1);
      await command(tester, LogicalKeyboardKey.keyC);
      expect(clip.text, 'r4 c1');
    }, variant: linux);

    testWidgets('with selected rows Ctrl+C copies them whole', (tester) async {
      clip.install(tester);
      await pumpTable(
        tester,
        table(
          selection: MzTableSelection.rows(
            selected: const MzSelectedRows({2, 5}),
            onChanged: (_) {},
            selectOnTap: null,
          ),
        ),
      );
      await clipTap(tester, 4, 1);
      await command(tester, LogicalKeyboardKey.keyC);
      expect(clip.text, 'r2 c0\tr2 c1\tr2 c2\nr5 c0\tr5 c1\tr5 c2');
    }, variant: linux);

    testWidgets('with selected rows a cut and Delete report those rows, a '
        'range per run', (tester) async {
      clip.install(tester);
      await pumpTable(
        tester,
        table(
          selection: MzTableSelection.rows(
            selected: const MzSelectedRows({2, 3, 5}),
            onChanged: (_) {},
            selectOnTap: null,
          ),
        ),
      );
      await clipTap(tester, 4, 1);
      await command(tester, LogicalKeyboardKey.keyX);
      expect(
        clip.text,
        'r2 c0\tr2 c1\tr2 c2\nr3 c0\tr3 c1\tr3 c2\nr5 c0\tr5 c1\tr5 c2',
      );
      const copied = [MzCellRange(2, 0, 3, 2), MzCellRange(5, 0, 5, 2)];
      expect(cuts, copied);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(clears, copied);
    }, variant: linux);

    testWidgets('with a focused row Ctrl+C, a cut and Delete take the whole '
        'row', (tester) async {
      clip.install(tester);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 10,
          columns: _s4Columns,
          itemExtent: 30,
          navigation: const MzTableNavigation.rows(),
          clipboard: MzTableClipboard(
            onCut: (event) => cuts.addAll(event.ranges),
            onClear: (event) => clears.addAll(event.ranges),
          ),
        ),
      );
      await clipTap(tester, 4, 2);
      await command(tester, LogicalKeyboardKey.keyC);
      expect(clip.text, 'r4 c0\tr4 c1\tr4 c2');
      await command(tester, LogicalKeyboardKey.keyX);
      expect(cuts, const [MzCellRange(4, 0, 4, 2)]);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(clears, const [MzCellRange(4, 0, 4, 2)]);
    }, variant: linux);

    testWidgets('the checkbox column is left out of a copy', (tester) async {
      clip.install(tester);
      await pumpTable(
        tester,
        table(
          selection: MzTableSelection.rows(
            selected: const MzSelectedRows({1}),
            onChanged: (_) {},
            checkboxColumn: const MzCheckboxColumn(),
            selectOnTap: null,
          ),
        ),
      );
      // The checkbox column comes first: the third shown column is c1.
      await clipTap(tester, 4, 2);
      await command(tester, LogicalKeyboardKey.keyC);
      expect(clip.text, 'r1 c0\tr1 c1\tr1 c2');
    }, variant: linux);

    testWidgets('Ctrl+V hands parsed TSV to onPaste at the range start', (
      tester,
    ) async {
      clip
        ..install(tester)
        ..text = 'x\ty\n"a\tb"\tz';
      await pumpTable(tester, table());
      await selectRange(tester);
      await command(tester, LogicalKeyboardKey.keyV);
      await tester.pump();
      final paste = pastes.single;
      expect((paste.row, paste.column), (1, 0));
      expect(paste.values, [
        ['x', 'y'],
        ['a\tb', 'z'],
      ]);
    }, variant: linux);

    // The paste rule of a spreadsheet: one value fills the range, a block
    // repeats over a range that is an exact multiple of it, else it pastes
    // once from the range's top-left cell.
    for (final (text, values) in [
      (
        'v',
        [
          ['v', 'v'],
          ['v', 'v'],
        ],
      ),
      (
        'a\tb',
        [
          ['a', 'b'],
          ['a', 'b'],
        ],
      ),
      (
        'a\nb\nc',
        [
          ['a'],
          ['b'],
          ['c'],
        ],
      ),
    ]) {
      testWidgets(
        'Ctrl+V of a ${values.length} by ${values.first.length} paste '
        'over a 2 by 2 range (${text.length} characters)',
        (tester) async {
          clip
            ..install(tester)
            ..text = text;
          await pumpTable(tester, table());
          await selectRange(tester);
          await command(tester, LogicalKeyboardKey.keyV);
          await tester.pump();
          expect(pastes.single.values, values);
        },
        variant: linux,
      );
    }

    testWidgets('Ctrl+X copies, then reports the cut range', (tester) async {
      clip.install(tester);
      await pumpTable(tester, table());
      await selectRange(tester);
      await command(tester, LogicalKeyboardKey.keyX);
      expect(clip.text, 'r1 c0\tr1 c1\nr2 c0\tr2 c1');
      expect(cuts, const [MzCellRange(1, 0, 2, 1)]);
    }, variant: linux);

    testWidgets('Delete clears the range through onClear', (tester) async {
      clip.install(tester);
      await pumpTable(tester, table());
      await selectRange(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(clears, const [MzCellRange(1, 0, 2, 1)]);
    });

    testWidgets('with nothing focused or selected, nothing is copied or '
        'cleared', (tester) async {
      clip.install(tester);
      final node = FocusNode();
      addTearDown(node.dispose);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 10,
          columns: _s4Columns,
          itemExtent: 30,
          focusNode: node,
          clipboard: MzTableClipboard(
            onClear: (event) => event.ranges.forEach(clears.add),
          ),
        ),
      );
      node.requestFocus();
      await tester.pump();
      await command(tester, LogicalKeyboardKey.keyC);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(clip.text, isNull);
      expect(clears, isEmpty);
    }, variant: linux);

    testWidgets("the context menu's copy copies the range", (tester) async {
      clip.install(tester);
      VoidCallback? copy;
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 10,
          columns: _s4Columns,
          itemExtent: 30,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          clipboard: const MzTableClipboard(),
          contextMenuBuilder: (context, details) {
            copy = details.copy;
            return const SizedBox();
          },
        ),
      );
      await selectRange(tester);
      await clipTap(
        tester,
        2,
        0,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      copy!();
      await tester.pump();
      expect(clip.text, 'r1 c0\tr1 c1\nr2 c0\tr2 c1');
    });

    testWidgets("the context menu's copy on a row outside the selected rows "
        'copies the cell it opened on', (tester) async {
      clip.install(tester);
      VoidCallback? copy;
      VoidCallback? hide;
      Widget menuTable({MzTableNavigation? navigation}) => MzTable.builder(
        rowCount: 10,
        rowKey: (i) => i,
        columns: _s4Columns,
        itemExtent: 30,
        navigation: navigation,
        clipboard: const MzTableClipboard(),
        selection: MzTableSelection.rows(
          selected: const MzSelectedRows({2}),
          onChanged: (_) {},
        ),
        contextMenuBuilder: (context, details) {
          copy = details.copy;
          hide = details.hide;
          return const SizedBox();
        },
      );
      // Each menu is closed before the next opens: the open menu's barrier
      // takes a right click outside it (legacy's builder menu had none).
      Future<void> menuOn(int row, int column) async {
        hide?.call();
        await tester.pumpAndSettle();
        await clipTap(
          tester,
          row,
          column,
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        copy!();
        await tester.pump();
      }

      await pumpTable(
        tester,
        menuTable(navigation: const MzTableNavigation.cells()),
      );
      await menuOn(7, 1);
      expect(clip.text, 'r7 c1');
      // On a selected row it copies the selected rows.
      await menuOn(2, 1);
      expect(clip.text, 'r2 c0\tr2 c1\tr2 c2');
      // Without a focused cell (keys off: a table that selects takes the
      // keys by default, review list 51), the row it opened on.
      await pumpTable(
        tester,
        menuTable(
          navigation: const MzTableNavigation.cells(
            focusMode: MzCellFocusMode.none,
          ),
        ),
      );
      await menuOn(5, 1);
      expect(clip.text, 'r5 c0\tr5 c1\tr5 c2');
    }, variant: linux);

    // A paste is the app's to write: with editing on, the table reports it
    // to onPaste and writes, stages or checks nothing.
    group('with editing, a paste is reported and written by the app', () {
      // Columns 'a' and 'b' edit ('b' takes numbers below 100), 'c' does not.
      final editable = <MzColumnNode>[
        for (final id in ['a', 'b', 'c'])
          MzColumn(
            id: id,
            title: id.toUpperCase(),
            width: const MzColumnWidth.fixed(clipColumnWidth),
            text: (row) => '$id$row',
            editor: id == 'c' ? null : textEditor,
            parse: id == 'b' ? int.parse : null,
          ),
      ];

      late List<MzCellEditEnd> edits;
      late MzTableController controller;

      setUp(() {
        edits = [];
        controller = MzTableController();
      });
      tearDown(() => controller.dispose());

      Widget editTable({
        MzEditMode mode = MzEditMode.cell,
        MzTableClipboard? clipboard,
      }) => MzTable.builder(
        rowKey: (row) => row,
        rowCount: 10,
        columns: editable,
        itemExtent: 30,
        controller: controller,
        navigation: const MzTableNavigation.cells(),
        selection: const MzTableSelection.cells(),
        clipboard: clipboard ?? MzTableClipboard(onPaste: pastes.add),
        editing: MzTableEditing(
          mode: mode,
          onEdit: onCommit(edits.add, mode: mode),
        ),
      );

      testWidgets('each line is reported from the pasted cell, unparsed, and '
          'nothing is written', (tester) async {
        clip
          ..install(tester)
          ..text = 'x\t5\ty\nz\t7';
        await pumpTable(tester, editTable());
        await clipTap(tester, 2, 0);
        await command(tester, LogicalKeyboardKey.keyV);
        await tester.pump();
        final paste = pastes.single;
        expect((paste.row, paste.column), (2, 'a'));
        expect(paste.values, [
          ['x', '5', 'y'],
          ['z', '7'],
        ]);
        expect(edits, isEmpty);
      }, variant: linux);

      testWidgets('without onPaste a paste writes nothing', (tester) async {
        clip
          ..install(tester)
          ..text = 'x\t500\nz\tnope';
        await pumpTable(tester, editTable(clipboard: const MzTableClipboard()));
        await clipTap(tester, 2, 0);
        await command(tester, LogicalKeyboardKey.keyV);
        await tester.pump();
        expect(edits, isEmpty);
        expect(pastes, isEmpty);
      }, variant: linux);

      testWidgets('in batch mode a paste is reported; the table stages '
          'nothing', (tester) async {
        clip
          ..install(tester)
          ..text = 'x\nz';
        await pumpTable(tester, editTable(mode: MzEditMode.batch));
        await clipTap(tester, 2, 0);
        await command(tester, LogicalKeyboardKey.keyV);
        await tester.pump();
        expect(edits, isEmpty);
        expect(pastes.single.values, [
          ['x'],
          ['z'],
        ]);
        // The app hands back nothing staged: no cell paints a pasted value.
        expect(columnTexts(tester, 'a'), isNot(contains('x')));
      }, variant: linux);

      testWidgets('a cut without onCut copies and reports to onClear', (
        tester,
      ) async {
        clip.install(tester);
        await pumpTable(tester, table(withCut: false));
        await selectRange(tester);
        await command(tester, LogicalKeyboardKey.keyX);
        expect(clip.text, 'r1 c0\tr1 c1\nr2 c0\tr2 c1');
        expect(clears, const [MzCellRange(1, 0, 2, 1)]);
      }, variant: linux);

      testWidgets('a cut with neither report only copies', (tester) async {
        clip.install(tester);
        await pumpTable(tester, editTable(clipboard: const MzTableClipboard()));
        await clipTap(tester, 4, 1);
        await command(tester, LogicalKeyboardKey.keyX);
        expect(clip.text, 'b4');
        expect(edits, isEmpty);
      }, variant: linux);
    });

    testWidgets('a range dragged over a group row copies the rows on both '
        'sides of it', (tester) async {
      clip.install(tester);
      // Rows 0, 1, a group row, then rows 2 and 3 (indexes 3 and 4).
      MzTableRowKind kind(int i) =>
          i == 2 ? const MzTableRowKind.group(level: 0) : MzTableRowKind.row;
      await pumpTable(
        tester,
        MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: 5,
            rowKey: (i) => i,
            rowKindAt: kind,
            groupRowOf: (i) => i > 2 ? 2 : null,
            groupAt: (i) => i == 2
                ? const MzTableGroup(
                    key: 'g',
                    columnId: 0,
                    value: 'G',
                    depth: 0,
                    count: 2,
                    collapsed: false,
                  )
                : null,
          ),
          columns: [
            for (var c = 0; c < 3; c++)
              MzColumn(
                id: c,
                title: 'C$c',
                width: const MzColumnWidth.fixed(clipColumnWidth),
                // The data row behind index i.
                text: (i) => 'r${i < 2 ? i : i - 1} c$c',
              ),
          ],
          itemExtent: 30,
          grouping: const MzTableGrouping(pinned: false),
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          clipboard: const MzTableClipboard(),
        ),
      );
      // Up from the last row over the group row to row 0, one row per move.
      final mouse = await tester.startGesture(
        clipCellCenter(tester, 4, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (final row in [3, 1, 0]) {
        await mouse.moveTo(clipCellCenter(tester, row, 1));
        await tester.pump();
      }
      await mouse.up();
      await tester.pump();
      await command(tester, LogicalKeyboardKey.keyC);
      expect(
        clip.text,
        'r0 c0\tr0 c1\nr1 c0\tr1 c1\nr2 c0\tr2 c1\nr3 c0\tr3 c1',
      );
    }, variant: linux);

    testWidgets('a column without text copies its formatted value', (
      tester,
    ) async {
      clip.install(tester);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 4,
          columns: [
            MzColumn(
              id: 'share',
              width: const MzColumnWidth.fixed(clipColumnWidth),
              value: (row) => row / 4,
              format: (v) => v is num ? '${(v * 100).round()} %' : '',
            ),
            MzColumn(
              id: 'amount',
              width: const MzColumnWidth.fixed(clipColumnWidth),
              value: (row) => row * 1.5,
            ),
          ],
          itemExtent: 30,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          clipboard: const MzTableClipboard(),
        ),
      );
      await selectRange(tester);
      await command(tester, LogicalKeyboardKey.keyC);
      expect(clip.text, '25 %\t1.50\n50 %\t3');
    }, variant: linux);

    testWidgets('a paste whose range rows go while the clipboard answers '
        'pastes nothing', (tester) async {
      // The clipboard answers once the rows changed: the range is an
      // address, so it now points at other rows than the ones pasted over.
      final answer = Completer<Object?>();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? answer.future : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      var shown = [for (var i = 0; i < 10; i++) i];
      late StateSetter rebuild;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable.builder(
              rowCount: shown.length,
              rowKey: (i) => shown[i],
              columns: _s4Columns,
              itemExtent: 30,
              navigation: const MzTableNavigation.cells(),
              selection: const MzTableSelection.cells(),
              clipboard: MzTableClipboard(onPaste: pastes.add),
            );
          },
        ),
      );
      await selectRange(tester);
      await command(tester, LogicalKeyboardKey.keyV);
      rebuild(
        () => shown = [
          for (final r in shown)
            if (r != 1) r,
        ],
      );
      await tester.pump();
      answer.complete({'text': 'x'});
      await tester.pump();
      expect(pastes, isEmpty);
    });
  });
  group('mz_table_clipboard_paste_announce_test', () {
    late List<String> heard;
    late List<int> qty;
    late Map<int, String> errors;
    var clipboard = '';

    /// The app's paste: each pasted line to the next row, parsed; a value
    /// that does not parse keeps its error, and a screen reader hears it.
    ValueChanged<MzCellPaste> onPaste(BuildContext Function() context) =>
        (paste) {
          var failed = 0;
          for (final (k, line) in paste.values.indexed) {
            final at = paste.targetRows[k];
            final value = int.tryParse(line.first ?? '');
            if (value == null) {
              errors[at] = 'Not a number: ${line.first}';
              failed++;
            } else {
              qty[at] = value;
            }
          }
          if (failed == 0 || !SemanticsBinding.instance.semanticsEnabled) {
            return;
          }
          final c = context();
          unawaited(
            SemanticsService.sendAnnouncement(
              View.of(c),
              paste.values.length == 1
                  ? errors[paste.row]!
                  : MzTableLocalizations.of(c).pasteRejected(failed),
              Directionality.of(c),
            ),
          );
        };

    Future<void> pump(WidgetTester tester) async {
      errors = {};
      late BuildContext context;
      heard = [];
      qty = [1, 2, 3];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': clipboard} : null,
      );
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            message,
          ) async {
            final map = message as Map;
            if (map['type'] == 'announce') {
              heard.add('${(map['data'] as Map)['message']}');
            }
            return null;
          });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger
          ..setMockMethodCallHandler(SystemChannels.platform, null)
          ..setMockDecodedMessageHandler<dynamic>(
            SystemChannels.accessibility,
            null,
          );
      });
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final node = FocusNode();
      addTearDown(node.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 300,
                child: Builder(
                  builder: (c) {
                    context = c;
                    return MzTable.builder(
                      rowCount: qty.length,
                      rowKey: (i) => i,
                      controller: controller,
                      focusNode: node,
                      columns: [
                        MzColumn(
                          id: 'qty',
                          width: const MzColumnWidth.fixed(100),
                          text: (i) => '${qty[i]}',
                        ),
                      ],
                      editing: MzTableEditing(onEdit: (_) {}),
                      clipboard: MzTableClipboard(
                        onPaste: onPaste(() => context),
                      ),
                      navigation: const MzTableNavigation.cells(),
                      selection: const MzTableSelection.cells(),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      controller.range.startRange(0, 'qty');
      node.requestFocus();
      await tester.pump();
    }

    Future<void> paste(WidgetTester tester, String text) async {
      clipboard = text;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    final linux = TargetPlatformVariant.only(TargetPlatform.linux);

    testWidgets('control: a paste the app takes announces nothing', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pump(tester);
        await paste(tester, '7');
        expect(qty.first, 7);
        expect(heard, isEmpty);
      });
    }, variant: linux);

    testWidgets('a rejected one-cell paste announces its error', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pump(tester);
        await paste(tester, 'abc');
        expect(qty.first, 1);
        final error = errors[0];
        expect(error, isNotNull);
        expect(heard, [error]);
      });
    }, variant: linux);

    testWidgets('a paste with rejected cells announces how many', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pump(tester);
        await paste(tester, 'x\n5\ny');
        expect(qty, [1, 5, 3]);
        expect(heard, ['2 pasted cells were not accepted']);
      });
    }, variant: linux);

    testWidgets(
      'without a screen reader nothing is announced',
      semanticsEnabled: false,
      (tester) async {
        await pump(tester);
        await paste(tester, 'abc');
        expect(heard, isEmpty);
      },
      variant: linux,
    );
  });
  group('mz_table_clipboard_rows_move_test', () {
    for (final (name, cutRange, move, expected)
        in <
          (String, MzCellRange?, List<int> Function(List<int>), List<List<int>>)
        >[
          (
            'a record inserted at the top',
            null,
            (ids) => [99, ...ids],
            [
              [1],
            ],
          ),
          (
            'a record inserted inside the cut rows, one cut record removed',
            const MzCellRange(1, 'a', 4, 'b'),
            // Record 3 goes, 50 comes between 1 and 2.
            (ids) => [0, 1, 50, 2, ...ids.skip(4)],
            [
              [1],
              [2, 4],
            ],
          ),
        ]) {
      testWidgets('a cut names the records whose text it copied: $name', (
        tester,
      ) async {
        final cuts = <MzCellCut>[];
        final controller = MzTableController();
        addTearDown(controller.dispose);
        late StateSetter rebuild;
        var ids = [for (var i = 0; i < 10; i++) i];
        final written = Completer<Object?>();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') return written.future;
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final columns = [
          for (final id in ['a', 'b'])
            MzColumn(
              id: id,
              width: const MzColumnWidth.fixed(100),
              text: (i) => '$id${ids[i]}',
            ),
        ];
        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              final list = ids;
              return MzTable(
                delegate: MzTableBuilderDelegate(
                  rowCount: list.length,
                  rowKey: (i) => list[i],
                  indexOfRowKey: (key) => list.indexOf(key as int),
                ),
                controller: controller,
                columns: columns,
                itemExtent: 30,
                editing: MzTableEditing(onEdit: (_) {}),
                navigation: const MzTableNavigation.cells(),
                selection: const MzTableSelection.cells(),
                clipboard: MzTableClipboard(onPaste: (_) {}, onCut: cuts.add),
              );
            },
          ),
        );
        controller.cursor.focusCell(1, 'b');
        if (cutRange != null) controller.range.setRange(cutRange);
        tester
            .widget<Focus>(
              find.byWidgetPredicate(
                (w) => w is Focus && w.focusNode?.debugLabel == 'MzTable',
              ),
            )
            .focusNode!
            .requestFocus();
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        // A live update inserts a record at the top while the clipboard
        // answers: record 1 is now at index 2.
        rebuild(() => ids = move(ids));
        await tester.pump();
        written.complete(null);
        await tester.pump();
        await tester.pump();
        expect(cuts, hasLength(1));
        final cut = cuts.single;
        // The app clears the records at the reported rows: the ones whose
        // text the cut copied, no other.
        expect([
          for (final range in cut.ranges)
            if (range.rows case (final top, final bottom))
              [for (var row = top; row <= bottom; row++) ids[row]],
        ], expected);
      });
    }

    testWidgets("the context menu's copy copies the record it opened on, "
        'when rows move under the open menu', (tester) async {
      final clip = TestClipboard()..install(tester);
      late StateSetter rebuild;
      var ids = [for (var i = 0; i < 10; i++) i];
      VoidCallback? copy;
      final columns = [
        for (final id in ['a', 'b'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(100),
            text: (i) => '$id${ids[i]}',
          ),
      ];
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            final list = ids;
            return MzTable.builder(
              rowCount: list.length,
              rowKey: (i) => list[i],
              indexOfRowKey: (key) => list.indexOf(key as int),
              columns: columns,
              itemExtent: 30,
              navigation: const MzTableNavigation.cells(),
              clipboard: const MzTableClipboard(),
              contextMenuBuilder: (context, details) {
                copy = details.copy;
                return const SizedBox();
              },
            );
          },
        ),
      );
      await clipTap(
        tester,
        3,
        1,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      // A live update inserts a record at the top while the menu is open.
      rebuild(() => ids = [99, ...ids]);
      await tester.pump();
      copy!();
      await tester.pump();
      expect(clip.text, 'b3');
    });
  });

  group('regressions & coverage', () {
    final linux = TargetPlatformVariant.only(TargetPlatform.linux);

    testWidgets('1M-row Ctrl+A then Ctrl+V caps tiling and avoids OOM', (
      tester,
    ) async {
      final clip = TestClipboard()
        ..text = 'val'
        ..install(tester);
      final pasted = <MzCellPaste>[];
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 1000000,
          columns: [
            for (final id in ['a', 'b'])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(100),
                text: (i) => '$id$i',
              ),
          ],
          itemExtent: 30,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          clipboard: MzTableClipboard(onPaste: pasted.add),
        ),
      );
      await clipTap(tester, 0, 0);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(clip.text, 'val');
      expect(pasted, hasLength(1));
      expect(pasted.single.values.length, 1000000);
      expect(pasted.single.values.first, ['val', 'val']);
      expect(pasted.single.values.last, ['val', 'val']);
    }, variant: linux);

    testWidgets('selected whole columns copy side by side, and single cells '
        'at their places in one grid', (tester) async {
      final clip = TestClipboard()..install(tester);
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 3,
          columns: [
            for (final id in ['a', 'b', 'c'])
              MzColumn(
                id: id,
                title: id.toUpperCase(),
                width: const MzColumnWidth.fixed(80),
                text: (i) => '$id$i',
              ),
          ],
          itemExtent: 30,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          clipboard: const MzTableClipboard(copyHeaders: true),
        ),
      );
      await clipTap(tester, 0, 0);
      controller.range.setRanges(const [
        MzCellRange.column('a'),
        MzCellRange.column('c'),
      ]);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(clip.text, 'A\tC\na0\tc0\na1\tc1\na2\tc2');

      controller.range
        ..startRange(2, 'c')
        ..startRange(0, 'a', add: true);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(clip.text, 'A\tC\na0\t\n\tc2');
    }, variant: linux);

    testWidgets('merged cell copy drops covered columns, pending edit value '
        'copies, and paste onto covered merged cell resolves start', (
      tester,
    ) async {
      final clip = TestClipboard()..install(tester);
      final pasted = <MzCellPaste>[];
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 3,
          rowKey: (i) => i,
          mergedCells: MzMergedCells(
            columnSpan: (row, col) => row == 1 && col.id == 'a' ? 2 : 1,
          ),
          columns: [
            for (final id in ['a', 'b', 'c'])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(80),
                text: (i) => '$id$i',
                format: (v) => 'fmt:$v',
              ),
          ],
          itemExtent: 30,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          editing: MzTableEditing(
            pending: const {
              0: {'a': 'staged'},
            },
            onEdit: (_) {},
          ),
          clipboard: MzTableClipboard(onPaste: pasted.add),
        ),
      );
      await clipTap(tester, 0, 0);
      // Copy single merged row (row 1 cols a..b): covered 'b' is dropped.
      controller.range.setRange(const MzCellRange(1, 'a', 1, 'b'));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(clip.text, 'a1');

      // Copy mixed rows (row 0 with pending edit + merged row 1): covered 'b'
      // on row 1 becomes empty string while column stays aligned.
      controller.range.setRange(const MzCellRange(0, 'a', 1, 'b'));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(clip.text, 'fmt:staged\tb0\na1\t');

      // Paste onto covered column 'b' of merged row 1 resolves to 'a' and
      // treats the single merged cell as width 1.
      clip.text = 'NEW';
      controller.range.setRange(const MzCellRange(1, 'b', 1, 'b'));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(pasted.last.row, 1);
      expect(pasted.last.column, 'a');
      expect(pasted.last.values, [
        ['NEW'],
      ]);
    }, variant: linux);

    testWidgets('paste handles PlatformException, group row start, and '
        'unmount during onRangeChanged', (tester) async {
      final pasted = <MzCellPaste>[];
      var throwPlatform = true;
      var mountedTable = true;
      var unmountOnRange = false;
      late StateSetter rebuild;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.getData') {
            if (throwPlatform) throw PlatformException(code: 'denied');
            return {'text': 'hi\nho'};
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
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            if (!mountedTable) return const SizedBox();
            return MzTable(
              delegate: GroupedRows(const [
                MzTableGroup(
                  key: 'g',
                  columnId: 'a',
                  value: 'g',
                  depth: 0,
                  count: 2,
                  collapsed: false,
                ),
                0,
                1,
              ]),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'r$i',
                ),
              ],
              itemExtent: 30,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              selection: MzTableSelection.cells(
                onRangeChanged: (_) {
                  if (unmountOnRange) rebuild(() => mountedTable = false);
                },
              ),
              clipboard: MzTableClipboard(onPaste: pasted.add),
            );
          },
        ),
      );
      await clipTap(tester, 1, 0);
      controller.range.setRange(const MzCellRange(0, 'a', 1, 'a'));
      await tester.pump();
      // First paste hits PlatformException: swallowed cleanly.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(pasted, isEmpty);
      expect(mountedTable, isTrue);

      // Second paste starts on group row 0 -> advances to row 1; then
      // onRangeChanged unmounts the table -> onPaste is NOT invoked.
      throwPlatform = false;
      unmountOnRange = true;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(mountedTable, isFalse);
      expect(pasted.single.row, 1);
    }, variant: linux);

    testWidgets('cut ignores removed column across async clipboard write '
        'and row-key copy handles stale and unindexed keys', (tester) async {
      final gate = Completer<void>();
      final cuts = <MzCellCut>[];
      var cols = ['a', 'b'];
      late StateSetter rebuild;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            await gate.future;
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
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable.builder(
              rowCount: 3,
              rowKey: (i) => 'k$i',
              columns: [
                for (final id in cols)
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(80),
                    text: (i) => '$id$i',
                  ),
              ],
              itemExtent: 30,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              selection: const MzTableSelection.cells(),
              clipboard: MzTableClipboard(onCut: cuts.add),
            );
          },
        ),
      );
      await clipTap(tester, 0, 0);
      controller.range.setRange(const MzCellRange(0, 'a', 1, 'b'));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      // Remove column 'a' before Clipboard.setData resolves; cut keeps 'b'.
      rebuild(() => cols = ['b']);
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(cuts.single.ranges, const [MzCellRange(0, 'b', 1, 'b')]);

      // Selected row copy with stale key + unindexed delegate linear scan.
      final clip = TestClipboard()..install(tester);
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 3,
          rowKey: (i) => 'k$i',
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(80),
              text: (i) => 'a$i',
            ),
          ],
          itemExtent: 30,
          navigation: const MzTableNavigation.rows(),
          selection: const MzTableSelection.rows(
            selected: MzSelectedRows({'k1', 'gone'}),
          ),
          clipboard: const MzTableClipboard(),
        ),
      );
      await clipTap(tester, 0, 0);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(clip.text, 'a1');

      // Same with indexed delegate + stale key: probes index and skips scan.
      var lookups = 0;
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 3,
          rowKey: (i) => 'k$i',
          indexOfRowKey: (k) {
            lookups++;
            return k == 'k0' ? 0 : null;
          },
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(80),
              text: (i) => 'a$i',
            ),
          ],
          itemExtent: 30,
          navigation: const MzTableNavigation.rows(),
          selection: const MzTableSelection.rows(
            selected: MzSelectedRows({'gone'}),
          ),
          clipboard: const MzTableClipboard(),
        ),
      );
      await clipTap(tester, 0, 0);
      lookups = 0;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(lookups, greaterThan(0));
    }, variant: linux);

    testWidgets(
      'copy swallows PlatformException and paste resolves merged anchor',
      (tester) async {
        const throwCopy = true;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData' && throwCopy) {
              throw PlatformException(code: 'denied');
            }
            if (call.method == 'Clipboard.getData') {
              return <String, dynamic>{'text': 'val'};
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
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final pastes = <MzCellPaste>[];
        await pumpTable(
          tester,
          MzTable.builder(
            controller: ctrl,
            autofocus: true,
            rowCount: 2,
            rowKey: (i) => i,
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
            mergedCells: MzMergedCells(
              columnSpan: (row, col) => col.id == 'a' ? 2 : 1,
            ),
            navigation: const MzTableNavigation.cells(),
            selection: const MzTableSelection.cells(),
            clipboard: MzTableClipboard(onPaste: pastes.add),
          ),
        );
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'b',
        );
        await tester.pump();
        // Copy hits PlatformException catch without throwing.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(tester.takeException(), isNull);
        // Paste on covered column 'b' resolves merged start column 'a' and
        // moves the cursor into the pasted range.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(pastes.single.column, 'a');
        expect(ctrl.cursor.value?.row, 0);
        expect(ctrl.cursor.value?.column, 'a');
      },
      variant: linux,
    );

    testWidgets(
      'paste moves cursor into pasted range when cursor was outside it',
      (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.getData') {
              return <String, dynamic>{'text': 'x\ty\nz\tw'};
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
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final pastes = <MzCellPaste>[];
        await pumpTable(
          tester,
          MzTable.builder(
            controller: ctrl,
            autofocus: true,
            rowCount: 4,
            rowKey: (i) => i,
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
            navigation: const MzTableNavigation.cells(),
            selection: const MzTableSelection.cells(),
            clipboard: MzTableClipboard(onPaste: pastes.add),
          ),
        );
        // Cursor sits at row 3, col 'b', while selection range is at row 0,
        // col 'a'.
        await clipTap(tester, 3, 1);
        ctrl.range.setRange(const MzCellRange.cell(0, 'a'));
        await tester.pump();
        expect(ctrl.cursor.value?.row, 3);
        expect(ctrl.cursor.value?.column, 'b');

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(pastes.single.targetRows, [0, 1]);
        expect(pastes.single.targetColumns, ['a', 'b']);
        expect(ctrl.cursor.value?.row, 0);
        expect(ctrl.cursor.value?.column, 'a');
      },
      variant: linux,
    );
  });
}
