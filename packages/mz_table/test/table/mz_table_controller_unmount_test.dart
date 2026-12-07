// An app-owned MzTableController outlives its table: after the table
// unmounts, no part of the controller keeps a listener of the table, and
// the table's states and render objects are freed while the controller
// is alive (a listener left on any part would keep them). Features on:
// cell navigation, batch editing with an open editor, row selection with
// a checkbox column, grouping, column reordering, the filter row and a
// status bar beside the table; MzTable and MzSliverTable. Ported from
// test/legacy/core/mz_table_controller_listeners_unmount_test.dart (the
// controller is no Listenable now: its parts are the cursor, the range
// and the draft). With the filter row too: its boxes' focus nodes are
// the box States' own (conformance-38b5 M3), not the controller's.
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/leak_probes.dart';

// Three groups of 20 rows: index 21 * g is group g's row.
const int _groupSize = 20;
const int _rowCount = 3 * (_groupSize + 1);

bool _isGroup(int i) => i % (_groupSize + 1) == 0;

final MzTableDelegate _rows = MzTableBuilderDelegate(
  rowCount: _rowCount,
  rowKey: (i) => i,
  indexOfRowKey: (key) => key is int && key < _rowCount ? key : null,
  rowKindAt: (i) =>
      _isGroup(i) ? const MzTableRowKind.group(level: 0) : MzTableRowKind.row,
  groupRowOf: (i) => _isGroup(i) ? null : i - i % (_groupSize + 1),
  groupAt: (i) => _isGroup(i)
      ? MzTableGroup(
          key: 'g${i ~/ (_groupSize + 1)}',
          columnId: 'a',
          value: 'g${i ~/ (_groupSize + 1)}',
          depth: 0,
          count: _groupSize,
          collapsed: false,
        )
      : null,
);

final List<MzColumnNode> _columns = [
  for (final id in ['a', 'b', 'c', 'd'])
    MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(150),
      text: (row) => '$id$row',
      editor: textEditor,
    ),
];

Widget _table(
  MzTableController controller, {
  required bool sliver,
  required bool filterRow,
}) {
  final selection = MzTableSelection.rows(
    selected: const MzSelectedRows({1}),
    onChanged: (_) {},
    checkboxColumn: const MzCheckboxColumn(),
  );
  final filtering = filterRow ? MzTableFiltering(onChanged: (_) {}) : null;
  const editing = MzTableEditing(mode: MzEditMode.batch);
  const navigation = MzTableNavigation.cells();
  const grouping = MzTableGrouping();
  final reordering = MzColumnReordering(onReorder: (_) {});
  final table = sliver
      ? CustomScrollView(
          slivers: [
            MzSliverTable(
              delegate: _rows,
              columns: _columns,
              controller: controller,
              selection: selection,
              filtering: filtering,
              editing: editing,
              navigation: navigation,
              grouping: grouping,
              columnReordering: reordering,
            ),
          ],
        )
      : MzTable(
          delegate: _rows,
          columns: _columns,
          controller: controller,
          selection: selection,
          filtering: filtering,
          editing: editing,
          navigation: navigation,
          grouping: grouping,
          columnReordering: reordering,
        );
  return Column(
    children: [
      Expanded(child: table),
      MzTableStatusBar(controller: controller, delegate: _rows),
    ],
  );
}

void main() {
  enableLeakTracking();

  for (final (sliver, filterRow) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    testWidgets('after unmount (sliver $sliver, filter row $filterRow) no '
        'part of the controller keeps a listener of the table', (tester) async {
      tester.view
        ..physicalSize = const Size(1200, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: _table(controller, sliver: sliver, filterRow: filterRow),
          ),
        ),
      );
      await tester.pump();
      // Focus a cell, open its editor, type, commit into pending, move.
      await tester.tapAt(const Offset(300, 150));
      await tester.pump();
      expect(controller.cursor.value, isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(EditableText).first, 'x');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      final mounted = weakTree(tester);

      // Unmount; the controller stays alive (app-owned).
      await expectAllFreed(tester, mounted);

      expect(
        {
          'cursor': controller.cursor.hasListeners,
          'range': controller.range.hasListeners,
          'draft': controller.draft.hasListeners,
          'clients': controller.hasClients,
        },
        {'cursor': false, 'range': false, 'draft': false, 'clients': false},
        reason: 'listeners left after unmount',
      );
    });
  }
}
