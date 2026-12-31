// The header row of a whole table: hidden columns drop from the leaf row;
// a column's data text style stays out of its header label.
//
// The 1:1 port of the stage-1 cases of
// test/legacy/header/mz_header_row_test.dart (rows by index; the app keeps
// the columns and passes a hidden one back with `hidden: true`, as
// MzColumn.hidden documents). The header labels are painted (blueprint
// §2.4), so a label's style is read where the header row lays it out, and
// the legacy count of the cell state widgets (a deleted internal) is the
// header row building no widget for its label. Not ported here: the group
// bands (st1c header bands), the sort tap, hover rebuilds and the click
// cursor (stage 2), the resize handle, column reorder and the drag cursor
// (stage 6), the windowed header's focus (stage 3).

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/semantics.dart';
import '../support/table_harness.dart';

MzColumn _col(String id, {bool hidden = false}) => MzColumn(
  id: id,
  width: const MzColumnWidth.fixed(100),
  title: 'h-$id',
  hidden: hidden,
  text: (row) => id,
);

Widget _host({Set<String> hidden = const {}}) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 800,
        height: 300,
        child: MzTableTheme(
          data: const MzTableThemeData(dataRowHeight: 30),
          child: MzTable(
            delegate: const MzTableBuilderDelegate(rowCount: 1),
            columns: [
              _col('a'),
              MzColumnGroup(
                id: 'money',
                label: 'Money',
                children: [
                  _col('b'),
                  MzColumnGroup(
                    id: 'tax',
                    label: 'Tax',
                    children: [
                      for (final id in ['c', 'd'])
                        _col(id, hidden: hidden.contains(id)),
                    ],
                  ),
                ],
              ),
              _col('e'),
            ],
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('hidden columns drop from the leaf row', (tester) async {
    await tester.pumpWidget(_host());
    expect(renderRow(tester, headerRow()).debugCellTexts['c'], 'h-c');
    await tester.pumpWidget(_host(hidden: {'c', 'd'}));
    final texts = renderRow(tester, headerRow()).debugCellTexts;
    expect(texts.containsKey('c'), isFalse);
    expect(texts.containsKey('d'), isFalse);
    expect(texts['b'], 'h-b');
    expect(texts['e'], 'h-e');
  });

  testWidgets('a column text style colors its cells, not its header label', (
    tester,
  ) async {
    const red = Color(0xffff0000);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MzTable.builder(
            rowCount: 2,
            columns: [
              MzColumn(
                id: 'a',
                title: 'Title',
                width: const MzColumnWidth.fixed(100),
                cellStyle: MzCellStyle.from(
                  textStyle: const TextStyle(color: red),
                ),
                cellBuilder: (_, cell) => Text('v${cell.row + 1}'),
              ),
            ],
          ),
        ),
      ),
    );
    Color? colorOf(String text) =>
        DefaultTextStyle.of(tester.element(find.text(text))).style.color;
    expect(colorOf('v1'), red);
    expect(colorOf('v2'), red);
    expect(
      renderRow(tester, headerRow()).debugTextStyles['a']?.color,
      isNot(red),
    );
    // The header row builds no widget for its label: it paints it.
    expect(find.text('Title'), findsNothing);
  });

  testWidgets('exiting a headerTooltip-only header cancels the waiting tip', (
    tester,
  ) async {
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 2,
        columns: [
          MzColumn(
            id: 'a',
            title: 'Alpha',
            headerTooltip: 'Alpha tooltip',
            width: const MzColumnWidth.fixed(150),
            text: (i) => 'a$i',
          ),
        ],
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(cellRect(tester, headerRow(), 'a')!.center);
    await tester.pump(const Duration(milliseconds: 200));
    // Exit header before the tooltip wait elapses.
    await mouse.moveTo(const Offset(5, 250));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Alpha tooltip'), findsNothing);
  });

  testWidgets(
    'tapping or long-pressing a group band over a minimized column does not '
    'open its strip or leaf menu',
    (tester) async {
      var minimized = true;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) => MzTable.builder(
            rowCount: 2,
            columns: [
              MzColumnGroup(
                id: 'g',
                label: 'Group',
                children: [
                  MzColumn(
                    id: 'm',
                    title: 'Min',
                    width: const MzColumnWidth.fixed(100),
                    minimized: minimized,
                    text: (i) => 'm$i',
                  ),
                ],
              ),
              MzColumn(
                id: 'b',
                title: 'Body',
                width: const MzColumnWidth.fixed(150),
                text: (i) => 'b$i',
              ),
            ],
            columnHiding: MzColumnHiding(
              onChanged: (c) {
                if (c is MzColumnMinimizeChange) {
                  setState(() => minimized = c.minimized);
                }
              },
            ),
            columnMenu: const MzColumnMenu(),
          ),
        ),
      );
      final header = tester.getRect(headerRow());
      // The group band sits above the leaf header row over minimized 'm'.
      final bandPoint = Offset(header.left + 20, header.top - 10);
      await tester.tapAt(bandPoint);
      await tester.pump();
      expect(minimized, isTrue);

      await tester.longPressAt(bandPoint);
      await tester.pumpAndSettle();
      expect(minimized, isTrue);
      expect(find.text('Hide column'), findsNothing);
    },
  );

  testWidgets('unmounting synchronously in onColumnTap does not throw', (
    tester,
  ) async {
    var show = true;
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => show
            ? MzTable.builder(
                rowCount: 2,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(120),
                    headerBuilder: (_) => const Text('Custom A'),
                    text: (i) => 'a$i',
                  ),
                ],
                columnMenu: const MzColumnMenu(),
                header: MzTableHeader(
                  onColumnTap: (_) {
                    setState(() => show = false);
                    return MzColumnIntent.handled;
                  },
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
    expect(find.text('Custom A'), findsOneWidget);
    await tester.tapAt(cellRect(tester, headerRow(), 'a')!.center);
    await tester.pump();
    expect(show, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'screen-reader header tap respects onColumnTap and announces sort on iOS',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await withSemantics(tester, () async {
          var blockTap = true;
          var keys = const <MzSortKey>[];
          await pumpTable(
            tester,
            StatefulBuilder(
              builder: (context, setState) => MzTable.builder(
                rowCount: 2,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'Alpha',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'a$i',
                  ),
                ],
                header: MzTableHeader(
                  onColumnTap: (_) => blockTap ? MzColumnIntent.handled : null,
                ),
                sorting: MzTableSorting(
                  sortKeys: keys,
                  onSort: (c) => setState(() => keys = c.keys),
                ),
              ),
            ),
          );
          final node = find.semantics.byLabel('Alpha').evaluate().single;
          tester.semantics.tap(find.semantics.byLabel('Alpha'));
          await tester.pump();
          expect(keys, isEmpty, reason: 'blocked by onColumnTap');

          blockTap = false;
          tester.takeAnnouncements();
          tester.semantics.tap(find.semantics.byLabel('Alpha'));
          await tester.pump();
          expect(keys, [const MzSortKey('a')]);
          final said = [for (final a in tester.takeAnnouncements()) a.message];
          expect(
            said.where((m) => m.contains('sorted ascending')),
            isNotEmpty,
            reason: 'node=$node said=$said',
          );
        });
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'non-reorderable locked header hovered and dragged across does not emit '
    'reorder or corrupt header cells',
    (tester) async {
      final events = <MzColumnReorderEvent>[];
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 3,
          columns: [
            MzColumn(
              id: 'id',
              title: 'ID (locked)',
              width: const MzColumnWidth.fixed(140),
              actions: const {
                MzColumnAction.pin,
                MzColumnAction.hide,
                MzColumnAction.resize,
                MzColumnAction.menu,
              },
              text: (i) => '$i',
            ),
            MzColumn(
              id: 'name',
              title: 'Name',
              width: const MzColumnWidth.fixed(140),
              text: (i) => 'row$i',
            ),
          ],
          columnReordering: MzColumnReordering(onReorder: events.add),
          columnHiding: MzColumnHiding(onChanged: (_) {}),
          columnMenu: const MzColumnMenu(),
          sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      final idCenter = cellRect(tester, headerRow(), 'id')!.center;
      await mouse.moveTo(idCenter);
      await tester.pump();
      // Hovering a locked column with a menu button mounts exactly one label.
      expect(find.text('ID (locked)'), findsOneWidget);
      // Dragging the locked column must emit zero reorder events.
      await mouse.down(idCenter);
      await mouse.moveBy(const Offset(120, 0));
      await tester.pump();
      await mouse.up();
      await tester.pumpAndSettle();
      expect(events, isEmpty);
      // Moving back to 'ID (locked)' and then away mounts/unmounts cleanly.
      await mouse.moveTo(idCenter);
      await tester.pump();
      expect(find.text('ID (locked)'), findsOneWidget);
      await mouse.moveTo(const Offset(5, 250));
      await tester.pump();
      expect(find.text('ID (locked)'), findsNothing);
    },
  );

  testWidgets(
    'headerBuilder with hovered columnMenu, semantics focus/menu, and '
    'headerTooltip exit cancellation',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpTable(
          tester,
          MzTable.builder(
            controller: controller,
            rowCount: 2,
            columns: [
              MzColumn(
                id: 'custom',
                title: 'Custom',
                headerTooltip: 'Full custom header',
                width: const MzColumnWidth.fixed(160),
                headerBuilder: (_) => const Text('CustomHdr'),
                text: (i) => 'c$i',
              ),
              MzColumn(
                id: 'other',
                title: 'Other',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'o$i',
              ),
            ],
            navigation: const MzTableNavigation.cells(),
            sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
            columnMenu: const MzColumnMenu(),
            tooltips: const MzCellTooltips(),
          ),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        final center = cellRect(tester, headerRow(), 'custom')!.center;
        await mouse.moveTo(center);
        await tester.pump(const Duration(milliseconds: 50));
        // Custom header builder stays visible beside hovered menu button.
        expect(find.text('CustomHdr'), findsOneWidget);
        // Exiting before tooltip delay cancels waiting header tooltip cleanly.
        await mouse.moveTo(const Offset(5, 250));
        await tester.pump();

        // Semantics focus and custom Column menu action on header node.
        final node = find.semantics
            .byPredicate(
              (n) =>
                  n.getSemanticsData().role == SemanticsRole.columnHeader &&
                  n.getSemanticsData().hasAction(SemanticsAction.focus),
            )
            .evaluate()
            .first;
        final owner = tester.renderObject(headerRow()).owner!.semanticsOwner!
          ..performAction(node.id, SemanticsAction.focus);
        await tester.pump();
        expect(controller.cursor.value?.isHeader, isTrue);
        final menuActionId = node
            .getSemanticsData()
            .customSemanticsActionIds!
            .firstWhere(
              (id) =>
                  CustomSemanticsAction.getAction(id)?.label == 'Column menu',
            );
        owner.performAction(
          node.id,
          SemanticsAction.customAction,
          menuActionId,
        );
        await tester.pumpAndSettle();
        expect(find.text('Sort ascending'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    },
  );

  for (final (resize, reorder) in [
    (true, true),
    (true, false),
    (false, true),
  ]) {
    testWidgets('a sortable header cell says its label on the node that sorts '
        '(resize: $resize, reorder: $reorder)', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final sorts = <MzSortChange>[];
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 3,
            columns: [
              MzColumn(
                id: 'name',
                title: 'Name',
                width: const MzColumnWidth.resizable(160),
                text: (i) => 'n$i',
              ),
              MzColumn(
                id: 'age',
                title: 'Age',
                width: const MzColumnWidth.resizable(120),
                text: (i) => '$i',
              ),
            ],
            sorting: MzTableSorting(sortKeys: const [], onSort: sorts.add),
            columnResizing: resize ? MzColumnResizing(onResize: (_) {}) : null,
            columnReordering: reorder
                ? MzColumnReordering(onReorder: (_) {})
                : null,
          ),
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        bool sortsNode(SemanticsNode n) {
          final data = n.getSemanticsData();
          return data.role == SemanticsRole.columnHeader &&
              data.hasAction(SemanticsAction.tap);
        }

        final sortNodes = find.semantics.byPredicate(sortsNode).evaluate();
        expect(
          sortNodes.map((n) => n.getSemanticsData().label),
          unorderedEquals(['Name', 'Age']),
        );
        // Said once: the label inside the cell is not a second node.
        expect(
          find.semantics
              .byPredicate((n) => n.getSemanticsData().label == 'Name')
              .evaluate(),
          hasLength(1),
        );
        // The resize and move actions stay reachable.
        if (resize) {
          expect(
            find.semantics.byPredicate(
              (n) => n.getSemanticsData().hasAction(SemanticsAction.increase),
            ),
            findsWidgets,
          );
        }
        if (reorder) {
          expect(
            find.semantics.byPredicate(
              (n) =>
                  n.getSemanticsData().customSemanticsActionIds?.any(
                    (id) =>
                        CustomSemanticsAction.getAction(id)?.label ==
                        'Move right',
                  ) ??
                  false,
            ),
            findsWidgets,
          );
        }
        final name = sortNodes.firstWhere(
          (n) => n.getSemanticsData().label == 'Name',
        );
        tester
            .renderObject(headerRow())
            .owner!
            .semanticsOwner!
            .performAction(name.id, SemanticsAction.tap);
        await tester.pump();
        expect(sorts, hasLength(1));
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets(
    'screen-reader header tap routes MzColumnIntent.select to column selection '
    'without sorting',
    (tester) async {
      await withSemantics(tester, () async {
        final sorts = <MzSortChange>[];
        final selected = <MzCellRangeChange>[];
        MzColumnIntent? intent = MzColumnIntent.select;
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 3,
            columns: [
              MzColumn(
                id: 'a',
                title: 'Alpha',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'a$i',
              ),
              MzColumn(
                id: 'b',
                title: 'Beta',
                actions: MzColumnAction.defaults.difference({
                  MzColumnAction.select,
                }),
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'b$i',
              ),
            ],
            header: MzTableHeader(onColumnTap: (_) => intent),
            sorting: MzTableSorting(sortKeys: const [], onSort: sorts.add),
            selection: MzTableSelection.columns(onRangeChanged: selected.add),
          ),
        );

        // MzColumnIntent.select selects 'a' and does not sort.
        tester.semantics.tap(find.semantics.byLabel('Alpha'));
        await tester.pump();
        expect(sorts, isEmpty);
        expect(selected.single.columns, {'a'});

        // MzColumnIntent.select on a non-selectable column does not fall
        // through to sorting.
        tester.semantics.tap(find.semantics.byLabel('Beta'));
        await tester.pump();
        expect(sorts, isEmpty);
        expect(selected, hasLength(1));

        // MzColumnIntent.sort still sorts cleanly.
        intent = MzColumnIntent.sort;
        tester.semantics.tap(find.semantics.byLabel('Alpha'));
        await tester.pump();
        expect(sorts.single.columnId, 'a');
      });
    },
  );
}
