// The extents a table declares: a header, a footer and rows of any number
// add up to the scroll range, an open detail area leaves the other rows
// where they were, and each extent is read once per change of the rows.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/table_harness.dart';

const _header = 40.0;
const _footer = 24.0;
const _viewport = 400.0;

double _extentOf(int row) => 20.0 + row % 1000 * 7 % 53;

Widget _table({
  required int rows,
  required ScrollController controller,
  bool pinnedHeader = false,
  bool footer = true,
  double? itemExtent,
  double? Function(int row)? itemExtentBuilder,
  Set<Object> open = const {},
  Object version = 0,
}) => MzTable.builder(
  rowCount: rows,
  rowKey: (i) => i,
  dataVersion: (rows, version),
  itemExtent: itemExtent,
  itemExtentBuilder: itemExtentBuilder,
  header: MzTableHeader(height: _header, pinned: pinnedHeader),
  footer: footer
      ? const MzTableFooter.totals(height: _footer, totals: {'a': 'T'})
      : null,
  rowDetails: MzRowDetails(
    expanded: open,
    builder: (_, _) => const SizedBox(height: 100),
  ),
  verticalDetails: ScrollableDetails.vertical(controller: controller),
  columns: [MzColumn(id: 'a', title: 'A', text: (i) => 'row $i')],
);

/// The tops of the data rows on screen.
Map<int, double> _tops(WidgetTester tester) => {
  for (final row in dataRowsOnScreen(tester).cast<RenderMzTableRow>())
    row.index: row.localToGlobal(Offset.zero).dy,
};

void main() {
  late ScrollController controller;
  setUp(() => controller = ScrollController());
  tearDown(() => controller.dispose());

  Future<void> pump(WidgetTester tester, Widget table) =>
      pumpTable(tester, table, size: const Size(300, _viewport));

  for (final pinned in [false, true]) {
    for (final footer in [false, true]) {
      final form =
          'header ${pinned ? 'pinned' : 'scrolling'}, '
          '${footer ? 'a footer' : 'no footer'}';

      testWidgets('$form: any number of rows adds up to the scroll range', (
        tester,
      ) async {
        for (final rows in [0, 1, 3, 100, 10000, 3, 0, 100]) {
          await pump(
            tester,
            _table(
              rows: rows,
              controller: controller,
              pinnedHeader: pinned,
              footer: footer,
              itemExtentBuilder: _extentOf,
            ),
          );
          var total = _header + (footer ? _footer : 0);
          for (var row = 0; row < rows; row++) {
            total += _extentOf(row);
          }
          if (rows == 0) continue;
          expect(
            controller.position.maxScrollExtent,
            math.max(0, total - _viewport),
            reason: '$rows rows',
          );
          controller.jumpTo(controller.position.maxScrollExtent);
          await tester.pump();
          expect(_tops(tester).keys, contains(rows - 1));
        }
      });

      testWidgets('$form: opening a row leaves the rows above it, and the '
          'scroll range grows by its detail area', (tester) async {
        for (final itemExtent in [30.0, null]) {
          Widget table(Set<Object> open) => _table(
            rows: 10000,
            controller: controller,
            pinnedHeader: pinned,
            footer: footer,
            itemExtent: itemExtent,
            itemExtentBuilder: itemExtent == null ? _extentOf : null,
            open: open,
          );
          await pump(tester, table(const {}));
          final max = controller.position.maxScrollExtent;
          controller.jumpTo(max / 2);
          await tester.pump();
          final before = _tops(tester);
          final opened = before.keys.reduce(math.min) + 2;
          await pump(tester, table({opened}));
          expect(controller.offset, max / 2);
          final after = _tops(tester);
          for (final MapEntry(key: row, value: top) in after.entries) {
            if (!before.containsKey(row)) continue;
            expect(top, before[row]! + (row > opened ? 100 : 0));
          }
          expect(controller.position.maxScrollExtent, max + 100);
        }
      });
    }
  }

  testWidgets('each extent is read once per change of the rows, and none '
      'while scrolling, for the same rows or as a detail opens', (
    tester,
  ) async {
    const rows = 20000;
    // Besides the pass over all rows, the rows built read their own.
    const shown = 100;
    var reads = 0;
    Widget table({int count = rows, Set<Object> open = const {}}) => _table(
      rows: count,
      controller: controller,
      open: open,
      itemExtentBuilder: (row) {
        reads++;
        return _extentOf(row);
      },
    );
    Future<int> readsOf(Future<void> Function() action) async {
      reads = 0;
      await action();
      return reads;
    }

    expect(
      await readsOf(() => pump(tester, table())),
      inInclusiveRange(rows, rows + shown),
    );
    expect(await readsOf(() => pump(tester, table())), lessThan(shown));
    for (var frame = 0; frame < 20; frame++) {
      expect(
        await readsOf(() async {
          controller.jumpTo(controller.offset + (frame.isEven ? 90 : 30000));
          await tester.pump();
        }),
        lessThan(shown),
      );
    }
    for (final open in [
      {5},
      {5, 15000},
      {15000},
      <Object>{},
      {5},
    ]) {
      expect(
        await readsOf(() => pump(tester, table(open: open))),
        lessThan(shown),
      );
    }
    expect(
      await readsOf(() => pump(tester, table(count: rows + 1, open: {5}))),
      inInclusiveRange(rows, rows + 1 + shown),
    );
  });

  testWidgets('a set of open rows changed in place counts as a change', (
    tester,
  ) async {
    final open = <Object>{};
    Widget table() =>
        _table(rows: 100, controller: controller, itemExtent: 30, open: open);
    await pump(tester, table());
    final max = controller.position.maxScrollExtent;
    open.add(1);
    await pump(tester, table());
    expect(controller.position.maxScrollExtent, max + 100);
    open.remove(1);
    await pump(tester, table());
    expect(controller.position.maxScrollExtent, max);
  });
}
