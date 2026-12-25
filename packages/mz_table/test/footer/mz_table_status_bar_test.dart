import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/counting_delegate.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_table_status_bar
  _run1(); // mz_table_status_bar_cost
  _run2(); // mz_table_status_bar_in_place_rows
}

// ---- footer/mz_table_status_bar_test.dart ----
// The status bar (footer/mz_table_status_bar.dart): row counts, the
// selected count, and the app's aggregates of the range, which update as
// the range changes, clamped to the rows.

void _run0() {
  testWidgets('row count, selected count and range aggregates', (tester) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    final asked = <MzCellRange>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MzTableStatusBar(
          controller: controller,
          delegate: const MzTableBuilderDelegate(rowCount: 5),
          selectedRowCount: 2,
          items: [
            const MzStatusItem.rowCount(),
            const MzStatusItem.selectedCount(),
            MzStatusItem.range(
              aggregates: (range) {
                asked.add(range);
                return {MzRangeAggregate.count: 3, MzRangeAggregate.sum: 1.5};
              },
            ),
            MzStatusItem.custom((_) => const Text('mine')),
          ],
        ),
      ),
    );
    expect(find.text('5 rows'), findsOneWidget);
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.textContaining('Sum'), findsNothing, reason: 'no range');
    expect(find.text('mine'), findsOneWidget);

    controller.range.setRange(
      const MzCellRange(1, 'a', MzCellRange.lastRow, 'b'),
    );
    await tester.pump();
    expect(asked.single, const MzCellRange(1, 'a', 4, 'b'));
    expect(find.text('Count: 3'), findsOneWidget);
    expect(find.text('Sum: ${MzColumn.defaultFormat(1.5)}'), findsOneWidget);
  });

  testWidgets('shows a selection made before the first frame, and the cells '
      'it takes once the table has its width', (tester) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    controller.range.setRange(const MzCellRange(0, 'e', 0, 'b'));
    const delegate = MzTableBuilderDelegate(rowCount: 5);
    await pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 440,
          child: Column(
            children: [
              Expanded(
                child: MzTable(
                  controller: controller,
                  delegate: delegate,
                  pinning: const MzTablePinning(
                    budget: MzPinBudget(maxLeading: MzPinExtent.pixels(100)),
                  ),
                  columns: [
                    for (final id in ['a', 'b', 'c', 'd', 'e'])
                      MzColumn(
                        id: id,
                        pin: id == 'c' || id == 'e' ? .leading : .none,
                        width: const MzColumnWidth.fixed(100),
                        text: (row) => '$id$row',
                      ),
                  ],
                  selection: const MzTableSelection.cells(),
                ),
              ),
              MzTableStatusBar(
                controller: controller,
                delegate: delegate,
                items: [
                  MzStatusItem.custom(
                    (_) => Text(
                      controller
                          .selectedCells()
                          .expand((cells) => cells.$2)
                          .join(' '),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('b d e'), findsOneWidget);
  });

  testWidgets('totalRows counts the whole source; no selection, no count', (
    tester,
  ) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MzTableStatusBar(
          controller: controller,
          delegate: const MzTableBuilderDelegate(rowCount: 5),
          totalRows: 1000,
          selectedRowCount: 0,
        ),
      ),
    );
    expect(find.text('1000 rows'), findsOneWidget);
    expect(find.textContaining('selected'), findsNothing);
  });
}

// ---- footer/mz_table_status_bar_test.dart ----
// The status bar's row count at 100,000 rows: the delegate's own data row
// count (`MzTableDelegate.itemRowCount`), else its row count, read once per
// build; a parent rebuild reads no row kind, with or without a data
// version, flat or grouped.

class _Versioned extends CountingDelegate {
  _Versioned(super.rows, super.calls);

  @override
  Object? get dataVersion => 1;
}

/// Groups of 100 over the rows, counting the table's calls; it says how
/// many data rows it has, as a data layer knows.
class _Grouped extends CountingDelegate {
  _Grouped(super.rows, super.calls);

  static const _size = 100;

  @override
  int get rowCount => rows.length + rows.length ~/ _size;

  @override
  int? get itemRowCount => rows.length;

  @override
  MzTableRowKind rowKindAt(int index) {
    calls.rowKindAt++;
    return index % (_size + 1) == 0
        ? const MzTableRowKind.group(level: 0)
        : MzTableRowKind.row;
  }

  @override
  Object? rowKey(int index) {
    calls.rowKey++;
    return index;
  }

  @override
  int? indexOfRowKey(Object key) {
    calls.indexOfRowKey++;
    return key is int && key >= 0 && key < rowCount ? key : null;
  }

  @override
  MzTableGroup? groupAt(int index) => index % (_size + 1) == 0
      ? MzTableGroup(
          key: 'g$index',
          columnId: 'c0',
          value: index,
          depth: 0,
          count: _size,
          collapsed: false,
        )
      : null;

  @override
  int? groupRowOf(int index) =>
      index % (_size + 1) == 0 ? null : index - index % (_size + 1);
}

final List<MzColumnNode> _columns = bigTableColumns();

void _run1() {
  for (final (versioned, grouped) in [
    (true, false),
    (false, false),
    (false, true),
  ]) {
    testWidgets('a parent rebuild with a status bar (dataVersion '
        '$versioned, grouped $grouped) reads no row kind', (tester) async {
      final calls = DelegateCalls();
      final groupedRows = _Grouped(bigRows, calls);
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpBigTable(
        tester,
        Host(
          builder: (context, host) {
            final d = grouped
                ? groupedRows
                : versioned
                ? _Versioned(bigRows, calls)
                : CountingDelegate(bigRows, calls);
            return Column(
              children: [
                Expanded(
                  child: MzTable(
                    delegate: d,
                    controller: controller,
                    columns: _columns,
                    grouping: grouped ? const MzTableGrouping() : null,
                  ),
                ),
                MzTableStatusBar(controller: controller, delegate: d),
              ],
            );
          },
        ),
      );
      expect(find.text('100000 rows'), findsOneWidget);
      final host = tester.state<HostState>(find.byType(Host));
      calls.reset();
      await measureFrame(tester, () async => host.update(), rows: tableRows);
      await unmount(tester);
      expect(calls.total, lessThan(visibleRows * 8), reason: '$calls');
    });
  }
}

// ---- footer/mz_table_status_bar_test.dart ----
// MzTableDelegate.dataVersion says a delegate that changes its rows in
// place (the same object) shows them when the table next builds; the
// status bar reads the delegate's count as it builds, so it counts rows
// added in place too.

/// A delegate over a list the app grows in place.
class _Growing extends MzTableDelegate {
  final List<int> items = [0, 1, 2];

  @override
  int get rowCount => items.length;
}

void _run2() {
  testWidgets('the row count follows rows added in place', (tester) async {
    final delegate = _Growing();
    final controller = MzTableController();
    addTearDown(controller.dispose);
    late StateSetter rebuild;
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          return Column(
            children: [
              Expanded(
                child: MzTable(
                  columns: [
                    MzColumn(id: 'a', title: 'A', text: (i) => 'row $i'),
                  ],
                  controller: controller,
                  delegate: delegate,
                  itemExtent: 30,
                ),
              ),
              MzTableStatusBar(
                controller: controller,
                delegate: delegate,
                items: const [MzStatusItem.rowCount()],
              ),
            ],
          );
        },
      ),
    );
    expect(find.text('3 rows'), findsOneWidget);
    rebuild(() => delegate.items.add(3));
    await tester.pump();
    // The table shows the new row ...
    expect(dataRow(3), findsOneWidget);
    // ... and the bar counts it.
    expect(find.text('4 rows'), findsOneWidget);
  });

  testWidgets('non-finite count does not throw and empty range adds no Wrap', (
    tester,
  ) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    const delegate = MzTableBuilderDelegate(rowCount: 3);
    var values = const <MzRangeAggregate, num>{};
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MzTableStatusBar(
          controller: controller,
          delegate: delegate,
          totalRows: 10,
          selectedRowCount: 2,
          items: [
            const MzStatusItem.rowCount(),
            MzStatusItem.range(aggregates: (_) => values),
            const MzStatusItem.selectedCount(),
          ],
        ),
      ),
    );
    // With no range, the outer Wrap has only 2 children (no phantom spacer).
    expect(tester.widget<Wrap>(find.byType(Wrap)).children, hasLength(2));

    // Empty aggregates map also adds no child to the outer Wrap.
    controller.range.setRange(const MzCellRange(0, 'a', 1, 'a'));
    await tester.pump();
    expect(tester.widget<Wrap>(find.byType(Wrap)).children, hasLength(2));

    // NaN and Infinity for MzRangeAggregate.count do not throw on .round().
    values = const {
      MzRangeAggregate.count: double.nan,
      MzRangeAggregate.sum: double.infinity,
    };
    controller.range.setRange(const MzCellRange(0, 'a', 2, 'a'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('NaN'), findsOneWidget);
    expect(find.textContaining('Infinity'), findsOneWidget);

    // debugFillProperties reports controller, delegate, counts, and items.
    final bar = tester.widget<MzTableStatusBar>(find.byType(MzTableStatusBar));
    final desc = bar.toStringDeep();
    expect(desc, contains('totalRows: 10'));
    expect(desc, contains('selectedRowCount: 2'));
    expect(desc, contains('rows: 3'));
  });
}
