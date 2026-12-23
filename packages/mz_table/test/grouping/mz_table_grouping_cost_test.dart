// Stage-5 cost guards of group rows at 100,000 data rows (perf_harness's
// view): mount, a jump to the middle, a parent rebuild with the same rows,
// a selection change, expanding a 50,000-row group, and Ctrl+End landing
// on the last row (D1), each counted in units of the rows shown (the
// action matrix's O(visible) budgets, support/action_cost_budgets.dart),
// plus one pass over new rows,
// over flat rows, a group row every 100 rows and two groups of 50,000;
// keyed, unkeyed and keyed without an index lookup; in both forms.
// Budgets are never raised (§7 of the design).

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/action_cost_budgets.dart'
    show ActionBudget, MatrixAction, click, ctrl;
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

/// One pass over the rows of a grouped table.
const _newRowReads = MatrixAction.newRowsReads * rowCountBig ~/ 1;

enum _Shape { flat, grouped, halves }

enum _Keys { keyed, unkeyed, noIndex }

/// 100,000 data rows in [shape]: a group row every 100 rows, or two
/// groups of 50,000 (the first [firstCollapsed]), each read in O(1) and
/// counted ([DelegateCalls.rowAt] counts the group reads).
class _Grouped extends MzTableDelegate {
  _Grouped(
    this.calls, {
    required this.shape,
    required this.keys,
    this.firstCollapsed = false,
    this.version = 0,
  });

  final DelegateCalls calls;
  final _Shape shape;
  final _Keys keys;
  final bool firstCollapsed;
  final int version;

  int get _size => switch (shape) {
    _Shape.flat => 0,
    _Shape.grouped => 100,
    _Shape.halves => rowCountBig ~/ 2,
  };

  @override
  Object? get dataVersion => (shape, firstCollapsed, version);

  @override
  int get rowCount => switch (shape) {
    _Shape.flat => rowCountBig,
    _ => rowCountBig + rowCountBig ~/ _size - (firstCollapsed ? _size : 0),
  };

  /// Row [index] in the layout with every group open.
  int _open(int index) => firstCollapsed && index > 0 ? index + _size : index;

  /// The group of row [index], and whether it is the group's row.
  (int, bool) _place(int index) {
    if (shape == _Shape.flat) return (-1, false);
    final at = _open(index);
    return (at ~/ (_size + 1), at % (_size + 1) == 0);
  }

  int _groupRow(int group) {
    final at = group * (_size + 1);
    return firstCollapsed && group > 0 ? at - _size : at;
  }

  @override
  MzTableRowKind rowKindAt(int index) {
    calls.rowKindAt++;
    return _place(index).$2
        ? const MzTableRowKind.group(level: 0)
        : MzTableRowKind.row;
  }

  @override
  int? groupRowOf(int index) {
    calls.rowAt++;
    final (group, isGroup) = _place(index);
    return group < 0 || isGroup ? null : _groupRow(group);
  }

  @override
  MzTableGroup? groupAt(int index) {
    calls.rowAt++;
    final (group, isGroup) = _place(index);
    if (!isGroup) return null;
    return MzTableGroup(
      key: 'g$group',
      columnId: 'c1',
      value: group,
      depth: 0,
      count: _size,
      collapsed: firstCollapsed && group == 0,
    );
  }

  @override
  Object? rowKey(int index) {
    calls.rowKey++;
    if (keys == _Keys.unkeyed) return null;
    final (group, isGroup) = _place(index);
    return isGroup ? 'g$group' : _open(index);
  }

  @override
  int? indexOfRowKey(Object key) {
    calls.indexOfRowKey++;
    if (keys != _Keys.keyed) return null;
    if (key is String) return _groupRow(int.parse(key.substring(1)));
    if (key is! int) return null;
    return firstCollapsed && key > 0
        ? (key <= _size ? null : key - _size)
        : key;
  }
}

final _columns = <MzColumnNode>[
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c',
      title: 'Column $c',
      width: const MzColumnWidth.fixed(125),
      pin: c == 0 ? MzColumnPin.leading : MzColumnPin.none,
      aggregate: c == 5 ? MzAggregate.sum : null,
      text: (row) {
        Calls.text++;
        return 'r$row c$c';
      },
    ),
];

typedef _Table = ({
  ScrollController down,
  MzTableController controller,
  DelegateCalls calls,
  HostState host,
  void Function(_Grouped Function(_Grouped rows) next) setRows,
  void Function(MzSelectedRows selected) select,
});

Future<_Table> _mount(
  WidgetTester tester, {
  required bool sliver,
  required _Shape shape,
  required _Keys keys,
  bool firstCollapsed = false,
  bool decorated = false,
  MzRowReordering? reordering,
}) async {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  final calls = DelegateCalls();
  var rows = _Grouped(
    calls,
    shape: shape,
    keys: keys,
    firstCollapsed: firstCollapsed,
  );
  var selected = MzSelectedRows.none;
  final down = ScrollController();
  addTearDown(down.dispose);
  final controller = MzTableController();
  addTearDown(controller.dispose);
  const navigation = MzTableNavigation.cells();
  final grouping = MzTableGrouping(
    onExpansionChanged: (_) {},
    // Resolved per group in view (the legacy group index's callers).
    decoration: decorated
        ? (group) => const MzGroupDecoration(
            decoration: BoxDecoration(color: Color(0xffeeeeee)),
          )
        : null,
  );
  Widget table() {
    // Row selection follows rows by key (contract, "Rows without keys";
    // mzDebugCheckRowKeys): the unkeyed rows run without it, as the
    // action matrix's needsKeys cases.
    final selection = keys == _Keys.unkeyed
        ? null
        : MzTableSelection.rows(selected: selected, onChanged: (_) {});
    return sliver
        ? CustomScrollView(
            controller: down,
            slivers: [
              MzSliverTable(
                delegate: rows,
                columns: _columns,
                itemExtent: rowH,
                navigation: navigation,
                selection: selection,
                grouping: grouping,
                controller: controller,
                rowReordering: reordering,
              ),
            ],
          )
        : MzTable(
            delegate: rows,
            columns: _columns,
            itemExtent: rowH,
            verticalDetails: ScrollableDetails.vertical(controller: down),
            navigation: navigation,
            selection: selection,
            grouping: grouping,
            controller: controller,
            rowReordering: reordering,
          );
  }

  await pumpApp(
    tester,
    Host(builder: (context, host) => table()),
    size: viewSize,
  );
  final host = tester.state<HostState>(find.byType(Host));
  return (
    down: down,
    controller: controller,
    calls: calls,
    host: host,
    setRows: (_Grouped Function(_Grouped rows) next) =>
        host.update(() => rows = next(rows)),
    select: (MzSelectedRows next) => host.update(() => selected = next),
  );
}

/// The rows mounted, group rows too (on screen and in the cache area).
int _shown() => find
    .byWidgetPredicate(
      (w) =>
          w is RawMzTableRow &&
          (w.role.name == 'data' || w.role.name == 'group'),
    )
    .evaluate()
    .length;

/// [run], counted from the action to the end of its frame, within the
/// O(visible) [budget]. An action that builds the table again with equal
/// values ([builds]) reads each painted cell the rows hold once more
/// (contract A1), at most, and one that gives new rows reads [newRowReads] of
/// them ([MatrixAction.newRowsReads]).
Future<void> _expectVisible(
  WidgetTester tester,
  _Table table, {
  required Future<void> Function() run,
  ActionBudget budget = const ActionBudget(),
  bool builds = false,
  int newRowReads = 0,
}) async {
  await tester.pump();
  final cells = mountedPaintedCells();
  table.calls.reset();
  Calls.reset();
  final probe = await measureFrame(tester, run, rows: tableRows);
  final shown = _shown();
  final limit = budget.limit(shown);
  final reason = '${table.calls}, text=${probe.text}; shown $shown';
  expect(shown, lessThan(100), reason: reason);
  expect(
    table.calls.total,
    lessThanOrEqualTo(limit.reads + newRowReads),
    reason: reason,
  );
  expect(
    probe.text,
    lessThanOrEqualTo(builds ? cells : limit.reads),
    reason: reason,
  );
  expect(
    probe.rowBuildItems.where((item) => item != null).length,
    lessThanOrEqualTo(limit.rowBuilds),
    reason: reason,
  );
  expect(probe.rowLayouts, lessThanOrEqualTo(limit.layouts), reason: reason);
}

void main() {
  for (final sliver in [false, true]) {
    for (final shape in _Shape.values) {
      for (final keys in _Keys.values) {
        final form =
            '${sliver ? 'sliver' : 'box'}, ${shape.name}, '
            '${keys.name}';
        Future<_Table> mount(WidgetTester tester) =>
            _mount(tester, sliver: sliver, shape: shape, keys: keys);

        testWidgets('$form: mount reads each row once and builds those it '
            'shows', (tester) async {
          final calls = DelegateCalls();
          await measureFrame(tester, () async {
            final t = await mount(tester);
            calls
              ..rowKindAt = t.calls.rowKindAt
              ..rowAt = t.calls.rowAt
              ..rowKey = t.calls.rowKey;
          }, rows: tableRows);
          final rows = _shown();
          expect(rows, lessThan(100));
          expect(
            calls.total,
            lessThanOrEqualTo(
              const ActionBudget().limit(rows).reads + _newRowReads,
            ),
            reason: '$calls; shown $rows',
          );
        });

        testWidgets('$form: a jump to the middle costs O(visible)', (
          tester,
        ) async {
          final table = await mount(tester);
          await _expectVisible(
            tester,
            table,
            run: () async =>
                table.down.jumpTo(table.down.position.maxScrollExtent / 2),
          );
        });

        // New list objects, the same rows: at most 4 reads per shown row,
        // no row builds (the lead's ruling for grouped tables).
        testWidgets('$form: new delegate, same rows reads 4 a row', (
          tester,
        ) async {
          final table = await mount(tester);
          await _expectVisible(
            tester,
            table,
            budget: const ActionBudget(reads: 4, rowBuilds: 0),
            builds: true,
            run: () async => table.setRows(
              (rows) => _Grouped(
                rows.calls,
                shape: rows.shape,
                keys: rows.keys,
                firstCollapsed: rows.firstCollapsed,
              ),
            ),
          );
        });

        // The legacy group index's table cases: group decorations and new
        // rows after a jump read the groups in view only.
        testWidgets('$form: decorations after a jump cost O(visible)', (
          tester,
        ) async {
          final table = await _mount(
            tester,
            sliver: sliver,
            shape: shape,
            keys: keys,
            decorated: true,
          );
          await _expectVisible(
            tester,
            table,
            run: () async =>
                table.down.jumpTo(table.down.position.maxScrollExtent / 2),
          );
        });

        testWidgets('$form: new rows after a jump cost O(visible) and one '
            'read of each', (tester) async {
          final table = await mount(tester);
          table.down.jumpTo(table.down.position.maxScrollExtent / 2);
          await tester.pump();
          await _expectVisible(
            tester,
            table,
            newRowReads: _newRowReads,
            run: () async => table.setRows(
              (rows) => _Grouped(
                rows.calls,
                shape: rows.shape,
                keys: rows.keys,
                version: rows.version + 1,
              ),
            ),
          );
        });

        // Row selection needs keys (the unkeyed rows have none).
        if (keys != _Keys.unkeyed) {
          testWidgets('$form: a selection change costs O(visible)', (
            tester,
          ) async {
            final table = await mount(tester);
            await _expectVisible(
              tester,
              table,
              run: () async => table.select(const MzSelectedRows({1, 2, 3})),
            );
          });
        }
      }
    }

    // A mouse drag of a row in the middle, over 30 moves and the drop,
    // reads the kinds of the rows it shows (the row drags of
    // test/legacy/grouping/mz_table_group_index_test.dart; measured there
    // at 189, the index once read every row's kind).
    for (final shape in [_Shape.grouped, _Shape.halves]) {
      final form = '${sliver ? 'sliver' : 'box'}, ${shape.name}';
      testWidgets('$form: a row drag in the middle reads O(visible) kinds', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        try {
          final moves = <MzRowReorderEnd>[];
          final table = await _mount(
            tester,
            sliver: sliver,
            shape: shape,
            keys: _Keys.keyed,
            reordering: MzRowReordering(
              displaceRows: false,
              onReorder: (event) {
                if (event case final MzRowReorderEnd end
                    when end.move != null) {
                  moves.add(end);
                }
              },
            ),
          );
          table.down.jumpTo(table.down.position.maxScrollExtent * 0.3);
          await tester.pump();
          table.calls.reset();
          final g = await tester.startGesture(
            const Offset(300, rowH * 5.5),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          for (var i = 0; i < 30; i++) {
            await g.moveBy(const Offset(0, 8));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await g.up();
          await tester.pumpAndSettle();
          final shown = _shown();
          expect(moves, hasLength(1));
          expect(
            table.calls.rowKindAt,
            lessThan(shown * 8),
            reason: '${table.calls}; shown $shown',
          );
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }

    for (final keys in _Keys.values) {
      final form = '${sliver ? 'sliver' : 'box'}, ${keys.name}';

      testWidgets('$form: expanding a 50k group costs O(visible) and one '
          'read of each row', (tester) async {
        final table = await _mount(
          tester,
          sliver: sliver,
          shape: _Shape.halves,
          keys: keys,
          firstCollapsed: true,
        );
        await _expectVisible(
          tester,
          table,
          newRowReads: _newRowReads,
          run: () async => table.setRows(
            (rows) => _Grouped(
              rows.calls,
              shape: _Shape.halves,
              keys: keys,
              version: 1,
            ),
          ),
        );
        // Its 50,000 rows came back after its group row.
        expect(dataRow(1), findsOneWidget);
      });

      // D1: Ctrl+End over two groups of 50,000 lands on the last row, in
      // view, at O(visible).
      testWidgets('$form: ctrl+end over 2 x 50k groups lands on the last '
          'row', (tester) async {
        final table = await _mount(
          tester,
          sliver: sliver,
          shape: _Shape.halves,
          keys: keys,
        );
        await click(tester);
        await tester.pump();
        await _expectVisible(
          tester,
          table,
          run: () => ctrl(tester, LogicalKeyboardKey.end),
        );
        await tester.pumpAndSettle();
        expect(
          table.down.position.pixels,
          table.down.position.maxScrollExtent,
          reason: 'Ctrl+End reveals the last row',
        );
        const last = rowCountBig + 2 - 1;
        expect(dataRow(last), findsOneWidget);
        expect(table.controller.cursor.value?.row, last);
      });
    }
  }
}
