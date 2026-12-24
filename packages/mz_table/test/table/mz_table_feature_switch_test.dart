// Features that come and go in one update. The keys and the menu wrap the rows
// in more widgets, so the rows move in the tree, and are attached again before
// they are updated: whatever they still listen to has to be alive until then.

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/fuzz_seeds.dart';
import '../support/table_harness.dart';

class _Marks extends MzCellMarks with ChangeNotifier {
  @override
  Set<Object> get markedColumns => const {'name'};
  @override
  bool isSavingAt(Object rowKey, Object columnId) => rowKey == 1;
}

enum _Feature {
  keys,
  menu,
  filterRow,
  guides,
  glow,
  marks,
  editing,
  ownController,
  reordering,
  swiping,
  tooltips,
  rowSelection,
}

void main() {
  final columns = testColumns(more: 3);
  late MzTableController controller;
  late _Marks marks;

  setUp(() {
    controller = MzTableController();
    marks = _Marks();
  });
  tearDown(() {
    controller.dispose();
    marks.dispose();
  });

  Widget table(Set<_Feature> on) {
    bool has(_Feature feature) => on.contains(feature);
    return MzTable.builder(
      rowCount: 8,
      rowKey: (row) => row,
      itemExtent: 36,
      columns: columns,
      controller: has(.ownController) ? null : controller,
      navigation: has(.keys) ? const MzTableNavigation.cells() : null,
      contextMenuBuilder: has(.menu) ? (_, _) => const SizedBox() : null,
      filtering: has(.filterRow) ? MzTableFiltering(onChanged: (_) {}) : null,
      cellMarks: has(.marks) ? marks : null,
      editing: has(.editing)
          ? MzTableEditing(
              onEdit: (_) {},
              saving: const {
                2: {'name'},
              },
            )
          : null,
      columnReordering: has(.reordering)
          ? MzColumnReordering(onReorder: (_) {})
          : null,
      rowSwiping: has(.swiping)
          ? MzRowSwiping(
              end: [MzSwipeAction(label: 'Remove', onPressed: (_) {})],
            )
          : null,
      tooltips: has(.tooltips) ? const MzCellTooltips() : null,
      selection: has(.rowSelection)
          ? MzTableSelection.rows(
              selected: const MzSelectedRows({1}),
              onChanged: (_) {},
            )
          : null,
      treeAt: (row) => MzTreeNode(
        depth: row == 0 ? 0 : 1,
        hasChildren: row == 0,
        expanded: true,
        isLastSibling: row == 0 || row == 7,
      ),
      tree: MzTableTree(
        column: 'name',
        guides: has(.guides)
            ? MzTreeGuides.solid(
                activeIndex: 3,
                highlight: has(.glow) ? const MzTreeGuideHighlight() : null,
              )
            : null,
      ),
    );
  }

  Future<void> hoverRow(WidgetTester tester, TestGesture mouse, int row) async {
    await mouse.moveTo(cellRect(tester, dataRow(row), 'name')!.center);
    await tester.pump(const Duration(milliseconds: 20));
  }

  testWidgets('tree guides go as the keys come', (tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer();
    await pumpApp(tester, table({.guides}));
    await hoverRow(tester, mouse, 2);
    await pumpApp(tester, table({.keys}));
    expect(tester.takeException(), isNull);
  });

  testWidgets('features switch together under the pointer', (tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer();
    for (final seed in fuzzSeeds(25)) {
      final random = math.Random(seed);
      final on = <_Feature>{};
      for (var step = 0; step < 6; step++) {
        final before = {...on};
        for (final feature in _Feature.values) {
          if (random.nextInt(3) > 0) continue;
          if (!on.remove(feature)) on.add(feature);
        }
        await pumpApp(tester, table({...on}));
        await hoverRow(tester, mouse, random.nextInt(6));
        expect(
          tester.takeException(),
          isNull,
          reason: 'seed $seed, step $step, from $before to $on',
        );
      }
    }
  });
}
