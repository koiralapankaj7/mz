// ignore_for_file: implementation_imports, invalid_use_of_internal_member

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSliverCounters, debugMzSliverCounters;
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/action_cost_budgets.dart';
import '../support/action_table.dart';
import '../support/perf_harness.dart';

void main() {
  group('mz table action matrix scale cost', () {
    for (final action in [
      ...navigationActions,
      ...selectionActions,
      ...dataActions,
      ...columnActions,
    ]) {
      final runs = casesOf(action).map((c) => c.id).toSet();
      for (final actionCase in switch (action.rows) {
        final rows? => _casesIn(rows),
        null => _cases,
      }) {
        if (!runs.contains(actionCase.id) ||
            (action.keylessSearch && actionCase.keys == ActionKeys.noIndex)) {
          continue;
        }
        final skip = knownFailureOf(action.name, actionCase);
        testWidgets(
          '${action.name} @ $actionCase costs the same at $rowCountBig and '
          '$rowCountHuge rows${skip == null ? '' : ' ($skip)'}',
          (tester) async {
            final (small, shown) = await measureAction(
              tester,
              actionCase,
              action,
              target: _small,
            );
            final smallList = _listWork;
            final (large, shownHuge) = await measureAction(
              tester,
              actionCase,
              action,
              target: _large,
            );
            expect(shownHuge, shown);
            const scale = rowCountHuge ~/ rowCountBig;
            // One pass over new rows: the rest is as before.
            expect(
              large.reads,
              action.rowReads(actionCase) > 0
                  ? lessThanOrEqualTo(small.reads * scale)
                  : small.reads,
              reason: '${action.name} @ $actionCase',
            );
            expect(
              (large.rowBuilds, large.layouts, large.paints),
              (small.rowBuilds, small.layouts, small.paints),
              reason:
                  '${action.name} @ $actionCase: $small at $rowCountBig '
                  'rows, $large at $rowCountHuge',
            );
            expect(large.elements, small.elements);
            // New rows lay out one piece per group, and a far jump moves
            // those it passes, by one sum each.
            for (final work in ['itemsLaidOut', 'offsetsShifted']) {
              final done = smallList.remove(work)!;
              expect(
                _listWork.remove(work),
                actionCase.rows == ActionRows.grouped
                    ? lessThanOrEqualTo((done + 1) * scale)
                    : done,
                reason: '${action.name} @ $actionCase: $work',
              );
            }
            expect(
              _listWork,
              smallList,
              reason: '${action.name} @ $actionCase',
            );
          },
          skip: skip != null,
        );
      }
    }
  });

  group('mz table action matrix cost', () {
    group('navigation', () {
      actionCostTests(navigationActions, target: matrixTarget);
    });
    group('selection', () {
      actionCostTests(selectionActions, target: matrixTarget);
    });
    group('data', () {
      actionCostTests(dataActions, target: matrixTarget);
    });
    group('columns', () {
      actionCostTests(columnActions, target: matrixTarget);
    });
  });
}

/// The list's work in the frame [_countFrame] counted last.
Map<String, int> _listWork = const {};

/// The layout counts of the table's lists, by list.
Map<RenderMzSliver, List<int>> _layoutCounts(WidgetTester tester) => {
  for (final list in tester.allRenderObjects.whereType<RenderMzSliver>())
    list: [
      list.debugItemsLaidOut,
      list.debugItemArraysAllocated,
      list.debugOffsetsShifted,
      list.debugFullLayouts,
    ],
};

/// The matrix's frame count of a table of [rowCount] rows, and the list's
/// work in it ([_listWork]).
Future<FrameCount> _countFrame(
  int rowCount,
  WidgetTester tester,
  Future<void> Function() action, {
  required RowTypes rows,
}) async {
  final before = _layoutCounts(tester);
  final counters = debugMzSliverCounters = MzSliverCounters();
  try {
    final count = await countActionFrame(tester, action, rows: rows);
    final layout = List.filled(4, 0);
    for (final MapEntry(key: list, value: now) in _layoutCounts(
      tester,
    ).entries) {
      for (var i = 0; i < now.length; i++) {
        layout[i] += now[i] - (before[list]?[i] ?? 0);
      }
    }
    _listWork = {
      ...counters.toMap()..remove('indexItemsRead'),
      'indexesMade': (counters.indexItemsRead / rowCount).round(),
      for (final (i, name) in const [
        'itemsLaidOut',
        'itemArraysAllocated',
        'offsetsShifted',
        'fullLayouts',
      ].indexed)
        name: layout[i],
    };
    return count;
  } finally {
    debugMzSliverCounters = null;
  }
}

ActionTarget _counted(ActionTarget target, int rowCount) => ActionTarget(
  table: target.table,
  pump: target.pump,
  shownRows: target.shownRows,
  rows: target.rows,
  countFrame: (tester, action, {required rows}) =>
      _countFrame(rowCount, tester, action, rows: rows),
);

final _small = _counted(matrixTarget, rowCountBig);
final _large = _counted(matrixTargetHuge, rowCountHuge);

/// Every key, row and form kind, each in some case.
const _cases = [
  ActionCase(ActionKeys.keyed, ActionRows.grouped, ActionForm.box),
  ActionCase(ActionKeys.unkeyed, ActionRows.twoGroups, ActionForm.sliver),
  ActionCase(ActionKeys.noIndex, ActionRows.flat, ActionForm.sliver),
];

/// The cases of an action that runs in [rows] only: keyed and unkeyed.
List<ActionCase> _casesIn(ActionRows rows) => [
  ActionCase(ActionKeys.keyed, rows, ActionForm.box),
  ActionCase(ActionKeys.unkeyed, rows, ActionForm.sliver),
];
