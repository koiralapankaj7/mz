// What a screen reader hears of an app row's cells (MzTableRow.cells
// cellSemantics) and of the row (semanticsLabel), outside a table and as a
// table's custom row.
//
// Replaces test/legacy/cell_row/mz_cell_row_render_semantics_cells_test.dart
// (MzCellRow is deleted, D6): its cases run on MzTableRow.cells, the row of
// the app's own cells. Its row-level disabled cell (MzCellRowCells
// .disabled) has no app-row successor: a data row's disabled cells are the
// table's (st9a, MzColumn.enabledOf); here a cell the app gives no state
// keeps the row's plain cell.

import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/semantics.dart';

/// The flags of the one semantics node labelled [label].
SemanticsFlags _flags(String label) =>
    find.semantics.byLabel(label).evaluate().single.flagsCollection;

final _plan = MzColumnPlan([
  for (final id in ['a', 'b', 'c', 'd'])
    MzColumn(id: id, width: const MzColumnWidth.fixed(80)),
]);

/// A row painting cells a to c and mounting d.
Widget _row({
  MzCellSemantics? Function(MzColumn column)? cellSemantics,
  ScrollController? controller,
  double width = 600,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        height: 48,
        child: MzTableHorizontalScroll(
          plans: [_plan],
          controller: controller,
          scrollbar: false,
          child: MzTableRow.cells(
            plan: _plan,
            height: 48,
            cellText: (column) => column.id == 'd' ? null : '${column.id}:r',
            cellBuilder: (context, column) => Text('${column.id}:r'),
            cellSemantics: cellSemantics,
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('painted and mounted cells report the given state', (
    tester,
  ) async {
    await withSemantics(tester, () async {
      await tester.pumpWidget(
        _row(
          cellSemantics: (column) => switch (column.id) {
            'a' => const MzCellSemantics(enabled: false, selected: true),
            'b' => const MzCellSemantics(focused: true),
            'd' => const MzCellSemantics(selected: true, focused: true),
            _ => null,
          },
        ),
      );
      // Painted: no widget per cell.
      expect(find.text('a:r'), findsNothing);
      final a = _flags('a:r');
      expect(a.isEnabled, Tristate.isFalse);
      expect(a.isSelected, Tristate.isTrue);
      // Not focusable: only the focused cell is.
      expect(a.isFocused, Tristate.none);
      final b = _flags('b:r');
      expect(b.isEnabled, Tristate.isTrue);
      expect(b.isSelected, Tristate.isFalse);
      expect(b.isFocused, Tristate.isTrue);
      // No state given: the row's plain cell.
      final c = _flags('c:r');
      expect(c.isEnabled, Tristate.none);
      expect(c.isSelected, Tristate.none);
      expect(c.isFocused, Tristate.none);
      // The mounted cell's node, around its Text.
      expect(find.text('d:r'), findsOneWidget);
      final d = tester.getSemantics(find.text('d:r')).parent!.flagsCollection;
      expect(d.isSelected, Tristate.isTrue);
      expect(d.isFocused, Tristate.isTrue);
      expect(d.isEnabled, Tristate.isTrue);
    });
  });

  testWidgets('a rebuild with new state updates the cells', (tester) async {
    await withSemantics(tester, () async {
      var selected = 'a';
      Widget build() => _row(
        cellSemantics: (column) =>
            MzCellSemantics(selected: column.id == selected),
      );
      await tester.pumpWidget(build());
      expect(_flags('a:r').isSelected, Tristate.isTrue);
      expect(_flags('b:r').isSelected, Tristate.isFalse);
      selected = 'b';
      await tester.pumpWidget(build());
      expect(_flags('a:r').isSelected, Tristate.isFalse);
      expect(_flags('b:r').isSelected, Tristate.isTrue);
    });
  });

  testWidgets(
    'without semantics the state is never asked for',
    semanticsEnabled: false,
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var calls = 0;
      MzCellSemantics? count(MzColumn column) {
        calls++;
        return const MzCellSemantics(selected: true);
      }

      Widget build() =>
          _row(cellSemantics: count, controller: scroll, width: 200);
      expect(SemanticsBinding.instance.semanticsEnabled, isFalse);
      await tester.pumpWidget(build());
      // Rebuilds and horizontal scrolling bring cells in and out of the
      // window.
      await tester.pumpWidget(build());
      scroll.jumpTo(120);
      await tester.pump();
      scroll.jumpTo(0);
      await tester.pump();
      expect(calls, 0);

      // A screen reader turns semantics on: each shown cell is asked.
      await withSemantics(tester, () async {
        await tester.pump();
        expect(calls, greaterThan(0));
        expect(_flags('a:r').isSelected, Tristate.isTrue);
      });
    },
  );

  testWidgets('a custom row of the table passes the state to its cells', (
    tester,
  ) async {
    await withSemantics(tester, () async {
      final columns = <MzColumnNode>[
        for (final id in ['a', 'b'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(100),
            text: (i) => '$id${i + 1}',
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: MzTable(
                columns: columns,
                itemExtent: 40,
                // The old frame row with its own cell semantics is a
                // custom row of the delegate.
                delegate: MzTableBuilderDelegate(
                  rowCount: 2,
                  rowKey: (i) => i + 1,
                  rowKindAt: (i) =>
                      i == 0 ? MzTableRowKind.custom : MzTableRowKind.row,
                  specialRowBuilder: (context, index, kind) => MzTableRow.cells(
                    plan: MzSliverTable.planOf(context),
                    cellText: (column) => '${column.id}1',
                    semanticsLabel: 'Frame row',
                    cellSemantics: (column) => MzCellSemantics(
                      enabled: column.id != 'b',
                      selected: column.id == 'a',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('a1'), findsNothing);
      expect(_flags('a1').isSelected, Tristate.isTrue);
      expect(_flags('a1').isEnabled, Tristate.isTrue);
      expect(_flags('b1').isSelected, Tristate.isFalse);
      expect(_flags('b1').isEnabled, Tristate.isFalse);
      expect(find.semantics.byLabel('Frame row'), findsOneWidget);
      // Rows without the option keep the table's state: with no selection
      // on, no selected state at all.
      expect(_flags('a2').isSelected, Tristate.none);
    });
  });
}
