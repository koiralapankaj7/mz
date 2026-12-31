import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/action_cost_budgets.dart' hide key;
import '../support/edit_harness.dart';
import '../support/keys_table.dart' as kt show tapCell;
import '../support/keys_table.dart' hide tapCell;
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

/// Rows that count the table's reads of them; [keyed] names them.
class _CountedRows extends MzTableDelegate {
  _CountedRows(this.calls, {required this.keyed});

  final DelegateCalls calls;
  final bool keyed;

  @override
  int get rowCount => rowCountBig;

  @override
  MzTableRowKind rowKindAt(int index) {
    calls.rowKindAt++;
    return MzTableRowKind.row;
  }

  @override
  Object? rowKey(int index) {
    calls.rowKey++;
    return keyed ? bigRows[index].id : null;
  }

  @override
  int? indexOfRowKey(Object key) {
    calls.indexOfRowKey++;
    return keyed ? key as int : null;
  }
}

Widget _editor(BuildContext context, MzTableVicinity cell, MzEditDraft draft) =>
    MzCellTextEditor(cell: cell, draft: draft);

final _columns = <MzColumnNode>[
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c',
      title: 'Column $c',
      width: const MzColumnWidth.fixed(125),
      pin: c == 0 ? MzColumnPin.leading : MzColumnPin.none,
      text: (row) {
        Calls.text++;
        return bigRows[row].at(c);
      },
      editor: _editor,
    ),
];

typedef _Table = ({
  ScrollController down,
  DelegateCalls calls,
  VoidCallback rebuild,
});

Future<_Table> _mount(
  WidgetTester tester, {
  required bool sliver,
  required bool keyed,
  int pendingEdits = 0,
  bool edits = true,
}) async {
  final calls = DelegateCalls();
  final delegate = _CountedRows(calls, keyed: keyed);
  final down = ScrollController();
  addTearDown(down.dispose);
  const navigation = MzTableNavigation.cells();
  // The app's pending edits, handed back as a new map of equal values
  // each build.
  Map<Object, Map<Object, Object?>> pending() => {
    for (var i = 0; i < pendingEdits; i++) i: {'c3': 'p$i'},
  };
  MzTableEditing? editing() =>
      edits ? MzTableEditing(onEdit: (_) {}, pending: pending()) : null;
  Widget table() => sliver
      ? CustomScrollView(
          controller: down,
          slivers: [
            MzSliverTable(
              delegate: delegate,
              columns: _columns,
              itemExtent: rowH,
              navigation: navigation,
              editing: editing(),
            ),
          ],
        )
      : MzTable(
          delegate: delegate,
          columns: _columns,
          itemExtent: rowH,
          verticalDetails: ScrollableDetails.vertical(controller: down),
          navigation: navigation,
          editing: editing(),
        );
  late StateSetter setState;
  await pumpApp(
    tester,
    StatefulBuilder(
      builder: (_, set) {
        setState = set;
        return table();
      },
    ),
  );
  return (down: down, calls: calls, rebuild: () => setState(() {}));
}

int _shown() => find
    .byWidgetPredicate((w) => w is RawMzTableRow && w.role.name == 'data')
    .evaluate()
    .length;

/// [run] after [setUp], counted from the action to the end of its frame,
/// within the O(visible) budget, building at most [rowBuilds] data rows.
Future<void> _expectVisible(
  WidgetTester tester,
  _Table table, {
  required Future<void> Function() run,
  Future<void> Function()? setUp,
  int? rowBuilds,
}) async {
  await click(tester);
  await tester.pump();
  if (setUp != null) await setUp();
  await tester.pump();
  table.calls.reset();
  Calls.reset();
  final probe = await measureFrame(tester, run, rows: tableRows);
  final shown = _shown();
  final limit = const ActionBudget().limit(shown);
  final reads = table.calls.total;
  final built = probe.rowBuildItems.where((item) => item != null).toList();
  final reason =
      '${table.calls}, text=${probe.text}; shown $shown; '
      'built $built';
  expect(reads, lessThanOrEqualTo(limit.reads), reason: reason);
  expect(probe.text, lessThanOrEqualTo(limit.reads), reason: reason);
  expect(
    built.length,
    lessThanOrEqualTo(rowBuilds ?? limit.rowBuilds),
    reason: reason,
  );
  expect(probe.rowLayouts, lessThanOrEqualTo(limit.layouts), reason: reason);
  expect(probe.rowPaints, lessThanOrEqualTo(limit.paints), reason: reason);
}

Future<void> _open(WidgetTester tester) async {
  await key(tester, LogicalKeyboardKey.enter);
  await tester.pump();
  expect(
    find.byType(EditableText),
    findsOneWidget,
    reason: 'Enter opens the editor',
  );
}

final _s1Linux = TargetPlatformVariant.only(TargetPlatform.linux);

MzColumn _s2Column(String id, {MzColumnPin pin = MzColumnPin.none}) => MzColumn(
  id: id,
  width: const MzColumnWidth.fixed(80),
  pin: pin,
  text: (_) => id,
  editor: textEditor,
);

void main() {
  group('mz_table_edit_actions_cost_test', () {
    // Ported from the legacy test/legacy/editing/mz_table_editing_semantics_cost_test.dart
    // and _semantics_rebuild_cost_test.dart (audit 5 PERF-A5-4): with a
    // semantics tree (testWidgets builds one) and editing on, a parent
    // rebuild with the same rows asks no cell again: O(visible rows) row-key
    // reads, as many as without editing. Legacy's budgets: at most 3 reads
    // per shown row (the first file) and fewer than 8 (the second).
    group('a parent rebuild with the same rows', () {
      final reads = <bool, int>{};
      for (final edits in [false, true]) {
        testWidgets('(editing $edits) asks no cell again', (tester) async {
          final table = await _mount(
            tester,
            sliver: false,
            keyed: true,
            edits: edits,
          );
          await tester.pump();
          table.calls.reset();
          await measureFrame(
            tester,
            () async => table.rebuild(),
            rows: tableRows,
          );
          final shown = _shown();
          final rowKey = table.calls.rowKey;
          reads[edits] = rowKey;
          final reason = '${table.calls}; shown $shown';
          expect(rowKey, lessThanOrEqualTo(shown * 3), reason: reason);
          expect(rowKey, lessThan(shown * 8), reason: reason);
          if (edits) expect(rowKey, reads[false], reason: reason);
        });
      }
    });

    for (final sliver in [false, true]) {
      for (final keyed in [true, false]) {
        final form =
            '${sliver ? 'sliver' : 'box'}, '
            '${keyed ? 'keyed' : 'unkeyed'}';

        Future<_Table> mount(WidgetTester tester, {int pendingEdits = 0}) =>
            _mount(
              tester,
              sliver: sliver,
              keyed: keyed,
              pendingEdits: pendingEdits,
            );

        if (!keyed) {
          // Lead ruling (stage 4): editing needs row identity; rows without
          // keys (their index) are refused, as legacy refused them.
          testWidgets('$form: an editable table says why its rows need '
              'keys', (tester) async {
            await mount(tester);
            final error = tester.takeException();
            expect(error, isA<FlutterError>());
            expect(
              '$error',
              allOf(
                contains('An editable table needs a key on every row.'),
                contains('ReorderableListView'),
                contains('rowKey:'),
              ),
            );
          });
          continue;
        }

        testWidgets('$form: Enter opens an editor, building its row alone', (
          tester,
        ) async {
          final table = await mount(tester);
          await _expectVisible(
            tester,
            table,
            rowBuilds: 1,
            run: () => key(tester, LogicalKeyboardKey.enter),
          );
          expect(find.byType(EditableText), findsOneWidget);
        });

        testWidgets('$form: typing in an editor builds no row', (tester) async {
          final table = await mount(tester);
          await _expectVisible(
            tester,
            table,
            rowBuilds: 0,
            setUp: () => _open(tester),
            run: () async => tester.testTextInput.enterText('typed'),
          );
        });

        testWidgets('$form: committing an editor builds its row alone', (
          tester,
        ) async {
          final table = await mount(tester);
          await _expectVisible(
            tester,
            table,
            rowBuilds: 1,
            setUp: () async {
              await _open(tester);
              tester.testTextInput.enterText('typed');
            },
            run: () async =>
                tester.testTextInput.receiveAction(TextInputAction.done),
          );
          expect(find.byType(EditableText), findsNothing);
        });

        testWidgets('$form: an arrow out of an editor builds the two rows', (
          tester,
        ) async {
          final table = await mount(tester);
          await _expectVisible(
            tester,
            table,
            rowBuilds: 2,
            setUp: () => _open(tester),
            run: () => key(tester, LogicalKeyboardKey.arrowDown),
          );
          expect(find.byType(EditableText), findsOneWidget);
        });

        testWidgets('$form: a click with 10k pending edits costs '
            'O(visible)', (tester) async {
          final table = await mount(tester, pendingEdits: 10000);
          await _expectVisible(
            tester,
            table,
            run: () => click(tester, clickOtherAt),
          );
        });
      }
    }
  });
  group('mz_table_edit_actions_enabled_runs_test', () {
    String? clipboard;
    late List<MzCellFill> fills;
    late List<MzCellPaste> pastes;
    late List<MzCellRange> cuts;
    late MzTableController controller;

    setUp(() {
      clipboard = null;
      fills = [];
      pastes = [];
      cuts = [];
      controller = MzTableController();
    });
    tearDown(() => controller.dispose());

    void mockClipboard(WidgetTester tester) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          switch (call.method) {
            case 'Clipboard.setData':
              clipboard = (call.arguments as Map)['text'] as String?;
            case 'Clipboard.getData':
              return {'text': clipboard};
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
    }

    /// Ten rows of columns a, b, c; [disabled] rows are disabled.
    Future<void> pump(
      WidgetTester tester, {
      Set<int> disabled = const {3},
      bool reports = true,
    }) => pumpTable(
      tester,
      MzTable.builder(
        rowCount: 10,
        rowKey: (r) => r,
        indexOfRowKey: (key) => key as int,
        columns: [
          for (final id in ['a', 'b', 'c'])
            MzColumn(
              id: id,
              width: const MzColumnWidth.fixed(editColumnWidth),
              text: (r) => '$id$r',
              editor: textEditor,
            ),
        ],
        itemExtent: editRowHeight,
        controller: controller,
        navigation: const MzTableNavigation.cells(),
        selection: const MzTableSelection.cells(),
        style: MzTableStyle(
          row: (i) =>
              disabled.contains(i) ? const MzRowStyle(enabled: false) : null,
        ),
        clipboard: MzTableClipboard(
          onPaste: reports ? pastes.add : null,
          onCut: reports ? (cut) => cuts.addAll(cut.ranges) : null,
        ),
        editing: MzTableEditing(onEdit: (_) {}, onFill: fills.add),
      ),
    );

    Future<void> select(WidgetTester tester, MzCellRange range) async {
      await tapCell(tester, 2, 'a');
      controller.range.setRange(range);
      await tester.pump();
    }

    Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump();
    }

    /// Drags the range's fill handle (the bottom trailing corner of row
    /// [from]'s cell b) to row [to].
    Future<void> drag(WidgetTester tester, int from, int to) async {
      final corner =
          cellRect(tester, dataRow(from), 'b')!.bottomRight -
          const Offset(1, 1);
      final mouse = await tester.startGesture(
        corner,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await mouse.moveTo(cellCenterOf(tester, to, 'b'));
      await tester.pump();
      await mouse.up();
      await tester.pump();
    }

    group('cut', () {
      testWidgets('a cut over a disabled row copies the rows around it', (
        tester,
      ) async {
        mockClipboard(tester);
        await pump(tester);
        await select(tester, const MzCellRange(2, 'a', 4, 'b'));
        await ctrl(tester, LogicalKeyboardKey.keyX);
        expect(clipboard, 'a2\tb2\na4\tb4');
        expect(cuts, const [
          MzCellRange(2, 'a', 2, 'b'),
          MzCellRange(4, 'a', 4, 'b'),
        ]);
      }, variant: _s1Linux);

      testWidgets('a cut over a disabled row without reports only copies', (
        tester,
      ) async {
        mockClipboard(tester);
        await pump(tester, reports: false);
        await select(tester, const MzCellRange(2, 'a', 4, 'a'));
        await ctrl(tester, LogicalKeyboardKey.keyX);
        expect(clipboard, 'a2\na4');
      }, variant: _s1Linux);
    });

    group('paste', () {
      testWidgets('onPaste over a disabled row is one event with every '
          'line, each in an enabled row', (tester) async {
        mockClipboard(tester);
        clipboard = 'x2\ty2\nx3\ty3\nx4\ty4\nx5\ty5';
        await pump(tester);
        await select(tester, const MzCellRange(2, 'a', 2, 'a'));
        await ctrl(tester, LogicalKeyboardKey.keyV);
        expect(pastes.map((p) => '${p.row} ${p.column} ${p.values}'), [
          '2 a [[x2, y2], [x3, y3], [x4, y4], [x5, y5]]',
        ]);
        expect(pastes.single.targetRows, [2, 4, 5, 6]);
      }, variant: _s1Linux);

      testWidgets('a paste that starts on a disabled row writes nothing', (
        tester,
      ) async {
        mockClipboard(tester);
        clipboard = 'x3\nx4';
        await pump(tester);
        // The range is set by code.
        await select(tester, const MzCellRange(3, 'a', 3, 'a'));
        await ctrl(tester, LogicalKeyboardKey.keyV);
        expect(pastes, isEmpty);
      }, variant: _s1Linux);

      testWidgets('onPaste with no disabled row is one event with every line, '
          'those past the last row by themselves', (tester) async {
        mockClipboard(tester);
        clipboard = 'x8\nx9\nx10';
        await pump(tester, disabled: const {});
        await select(tester, const MzCellRange(8, 'a', 8, 'a'));
        await ctrl(tester, LogicalKeyboardKey.keyV);
        expect(pastes.single.row, 8);
        expect(pastes.single.values, [
          ['x8'],
          ['x9'],
        ]);
        expect(pastes.single.overflow, [
          ['x10'],
        ]);
      }, variant: _s1Linux);

      testWidgets('a paste without onPaste writes nothing', (tester) async {
        mockClipboard(tester);
        clipboard = 'x2\nx3\nx4';
        await pump(tester, reports: false);
        await select(tester, const MzCellRange(2, 'a', 2, 'a'));
        await ctrl(tester, LogicalKeyboardKey.keyV);
        expect(pastes, isEmpty);
      }, variant: _s1Linux);
    });

    group('fill', () {
      testWidgets('Ctrl+D over a disabled row reports one fill of the rows '
          'around it', (tester) async {
        await pump(tester, disabled: const {4});
        await select(tester, const MzCellRange(2, 'a', 5, 'b'));
        await ctrl(tester, LogicalKeyboardKey.keyD);
        expect(fills, const [
          MzCellFill(
            source: MzCellRange(2, 'a', 2, 'b'),
            target: MzCellRange(2, 'a', 5, 'b'),
            sourceRows: [2],
            sourceColumns: ['a', 'b'],
            targetRows: [3, 5],
            targetColumns: ['a', 'b'],
            series: false,
          ),
        ]);
      }, variant: _s1Linux);

      testWidgets('dragging the fill handle down over disabled rows reports '
          'one fill, then selects the whole fill', (tester) async {
        await pump(tester, disabled: const {3, 6});
        await select(tester, const MzCellRange(1, 'a', 2, 'b'));
        await drag(tester, 2, 8);
        expect(fills, const [
          MzCellFill(
            source: MzCellRange(1, 'a', 2, 'b'),
            target: MzCellRange(1, 'a', 8, 'b'),
            sourceRows: [1, 2],
            sourceColumns: ['a', 'b'],
            targetRows: [4, 5, 7, 8],
            targetColumns: ['a', 'b'],
          ),
        ]);
        expect(
          controller.range.ranges.single,
          const MzCellRange(1, 'a', 8, 'b'),
        );
      }, variant: _s1Linux);

      testWidgets('a fill up over a disabled row reports one fill, its rows '
          'from the source outward', (tester) async {
        await pump(tester);
        await select(tester, const MzCellRange(5, 'a', 5, 'b'));
        await drag(tester, 5, 1);
        expect(fills, const [
          MzCellFill(
            source: MzCellRange(5, 'a', 5, 'b'),
            target: MzCellRange(5, 'a', 1, 'b'),
            sourceRows: [5],
            sourceColumns: ['a', 'b'],
            targetRows: [4, 2, 1],
            targetColumns: ['a', 'b'],
          ),
        ]);
      }, variant: _s1Linux);

      testWidgets('a fill with no disabled row is one report whose target '
          'holds the source', (tester) async {
        await pump(tester, disabled: const {});
        await select(tester, const MzCellRange(1, 'a', 2, 'b'));
        await drag(tester, 2, 5);
        expect(
          [for (final f in fills) (f.source, f.target)],
          const [(MzCellRange(1, 'a', 2, 'b'), MzCellRange(1, 'a', 5, 'b'))],
        );
      }, variant: _s1Linux);
    });
  });
  group('mz_table_edit_actions_tab_order_test', () {
    testWidgets('Tab follows the display order of pinned columns', (
      tester,
    ) async {
      // Declared a, b, c; c is pinned leading, so the row shows c, a, b.
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpKeys(
        tester,
        MzTable.builder(
          rowCount: 2,
          rowKey: (i) => i,
          columns: [
            _s2Column('a'),
            _s2Column('b'),
            _s2Column('c', pin: MzColumnPin.leading),
          ],
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(onEdit: (_) {}),
        ),
        width: 400,
      );
      (int, Object?) at() =>
          (controller.draft.cell!.row, controller.draft.cell!.column);
      // The editor opens on c0 (a double tap starts the edit).
      await kt.tapCell(tester, 0, 0);
      await key(tester, LogicalKeyboardKey.enter);
      expect(at(), (0, 'c'));
      await key(tester, LogicalKeyboardKey.tab);
      expect(at(), (0, 'a'));
      await key(tester, LogicalKeyboardKey.tab);
      expect(at(), (0, 'b'));
      // The row's last shown cell goes on to the next row's first.
      await key(tester, LogicalKeyboardKey.tab);
      expect(at(), (1, 'c'));
      // Shift+Tab goes back the same way.
      await chord(tester, LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.tab);
      expect(at(), (0, 'b'));
    });
  });
}
