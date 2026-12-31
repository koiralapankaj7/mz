import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart'
    show MzTableRowRole;

import '../support/grouped_rows.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart' show dataRow, rowsOf;

void main() {
  group('mz table grouping keys', () {
    late MzTableController controller;
    late List<Object> toggles;
    late List<String> announcements;

    setUp(() {
      controller = MzTableController();
      toggles = [];
      announcements = [];
    });
    tearDown(() => controller.dispose());

    void captureAnnouncements(WidgetTester tester) {
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, (
            message,
          ) async {
            final map = message! as Map<Object?, Object?>;
            if (map['type'] == 'announce') {
              final data = map['data']! as Map<Object?, Object?>;
              announcements.add(data['message']! as String);
            }
            return null;
          });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<Object?>(
              SystemChannels.accessibility,
              null,
            ),
      );
    }

    Widget table({
      MzTableNavigation navigation = const MzTableNavigation.cells(),
      MzTableGroupRowBuilder? groupRowBuilder,
      List<MzColumnNode>? columns,
      MzTableSelection? selection,
      ScrollController? horizontal,
      Set<String>? collapsedFirst,
    }) {
      final collapsed = <String>{...?collapsedFirst};
      return StatefulBuilder(
        builder: (context, setState) => MzTable(
          delegate: GroupedRows(_grouped(collapsed), keyOf: (e) => e),
          columns: columns ?? _columns,
          controller: controller,
          navigation: navigation,
          selection: selection,
          horizontalDetails: horizontal == null
              ? null
              : ScrollableDetails.horizontal(controller: horizontal),
          grouping: MzTableGrouping(
            groupRowBuilder: groupRowBuilder,
            onExpansionChanged: (change) {
              final key = change.key;
              setState(() {
                toggles.add(key);
                if (!collapsed.remove(key)) collapsed.add(key as String);
              });
            },
          ),
        ),
      );
    }

    Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    /// Taps the amount cell of the data row at [index].
    Future<void> tapAmount(WidgetTester tester, int index) async {
      final row = tester.getRect(dataRow(index));
      await tester.tapAt(Offset(row.left + 180, row.center.dy));
      await tester.pump();
    }

    Object? focusedKey() => controller.cursor.value?.rowKey;

    testWidgets('a cursor the app puts on a group row holds it as a row; the '
        'keys go on from it in its column', (tester) async {
      await pumpGrouped(tester, table());
      await tapAmount(tester, 1);
      controller.cursor.focusCell(3, 'amount', rowKey: 'West');
      await tester.pump();
      expect(groupRowRender(tester, 'West').debugRowFocused, isTrue);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'r3');
      expect(controller.cursor.value?.column, 'amount');
      expect(groupRowRender(tester, 'West').debugRowFocused, isFalse);
      // A key no row has: no group row shows the focus.
      controller.cursor.focusCell(3, 'amount', rowKey: 'North');
      await tester.pump();
      expect(groupRowRender(tester, 'West').debugRowFocused, isFalse);
    });

    testWidgets('a group row is a stop of Up and Down; Enter and Left / Right '
        'fold it through onExpansionChanged', (tester) async {
      await pumpGrouped(tester, table());
      await tapAmount(tester, 4);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedKey(), 'West');
      await key(tester, LogicalKeyboardKey.enter);
      expect(toggles, ['West']);
      // The folded group keeps the focus by its key.
      expect(focusedKey(), 'West');
      expect(find.text('r3'), findsNothing);
      expect(dataRow(4), findsNothing);
      // Right unfolds; Right again changes nothing.
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(toggles, ['West', 'West']);
      expect(dataRow(4), findsOneWidget);
      // Left folds, Space unfolds.
      await key(tester, LogicalKeyboardKey.arrowLeft);
      await key(tester, LogicalKeyboardKey.space);
      expect(toggles, ['West', 'West', 'West', 'West']);
      // Up and Down leave and find the group row by its key.
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedKey(), 'r2');
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'West');
      // Tab goes on to the next data row's first cell.
      await key(tester, LogicalKeyboardKey.tab);
      expect(focusedKey(), 'r3');
      expect(controller.cursor.value?.column, 'region');
    });

    testWidgets('a press on a group row gives it the cursor and the tap folds '
        'it once', (tester) async {
      await pumpGrouped(tester, table());
      // Header 40, then the East group row.
      await tester.tapAt(const Offset(60, 40 + 20));
      await tester.pump();
      expect(focusedKey(), 'East');
      expect(toggles, ['East']);
      await key(tester, LogicalKeyboardKey.arrowDown);
      // East is folded: down goes to West.
      expect(focusedKey(), 'West');
    });

    testWidgets('Ctrl+Home goes to a first group row; Home and End keep it', (
      tester,
    ) async {
      await pumpGrouped(tester, table());
      await tapAmount(tester, 4);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await key(tester, LogicalKeyboardKey.home);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(focusedKey(), 'East');
      await key(tester, LogicalKeyboardKey.end);
      expect(focusedKey(), 'East');
    });

    testWidgets('Shift+Down extends a range over a group row', (tester) async {
      await pumpGrouped(
        tester,
        MzTable(
          delegate: GroupedRows(_grouped(const {}), keyOf: (e) => e),
          columns: _columns,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          grouping: const MzTableGrouping(),
        ),
      );
      await tapAmount(tester, 2);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(focusedKey(), 'r3');
      expect(controller.range.ranges.single.rows, (2, 4));
    });

    testWidgets('a focused group row is announced with its state and place', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        captureAnnouncements(tester);
        await pumpGrouped(tester, table());
        await tapAmount(tester, 4);
        await key(tester, LogicalKeyboardKey.arrowUp);
        expect(announcements.last, 'West (1), expanded, Row 4 of 5');
        final said = announcements.length;
        await key(tester, LogicalKeyboardKey.enter);
        // Said once, as the app's fold reaches the row: of the rows it left,
        // as legacy says it.
        expect(announcements.length, said + 1);
        expect(announcements.last, 'West (1), collapsed, Row 4 of 4');
        await key(tester, LogicalKeyboardKey.enter);
        expect(announcements.length, said + 2);
        expect(announcements.last, 'West (1), expanded, Row 4 of 5');
      });
    });

    testWidgets('a custom group row says its fold too', (tester) async {
      await withSemantics(tester, () async {
        captureAnnouncements(tester);
        await pumpGrouped(
          tester,
          table(
            groupRowBuilder: (context, index, group) =>
                SizedBox(height: 40, child: Text('${group.value}')),
          ),
        );
        await tapAmount(tester, 4);
        await key(tester, LogicalKeyboardKey.arrowUp);
        expect(focusedKey(), 'West');
        final said = announcements.length;
        await key(tester, LogicalKeyboardKey.enter);
        expect(announcements.length, said + 1);
        expect(announcements.last, 'West (1), collapsed, Row 4 of 4');
      });
    });

    testWidgets('folds the app gives are never reported', (tester) async {
      var collapsed = <String>{};
      late StateSetter rebuild;
      await pumpGrouped(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable(
              delegate: GroupedRows(_grouped(collapsed), keyOf: (e) => e),
              columns: _columns,
              grouping: MzTableGrouping(onExpansionChanged: toggles.add),
            );
          },
        ),
      );
      rebuild(() => collapsed = {'East'});
      await tester.pumpAndSettle();
      expect(find.text('r1'), findsNothing);
      expect(toggles, isEmpty);
    });

    // The cases of the legacy
    // test/legacy/navigation/mz_table_navigation_cell_groups_test.dart the
    // ones above leave.

    testWidgets('Shift+Up to a group row with no row above reveals the '
        "range's end, where the focus stays", (tester) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await pumpGrouped(
        tester,
        table(
          columns: [
            ..._columns,
            MzColumn(
              id: 'note',
              width: const MzColumnWidth.fixed(400),
              text: (i) => 'note $i',
            ),
          ],
          selection: const MzTableSelection.cells(),
          horizontal: horizontal,
        ),
      );
      final row = tester.getRect(dataRow(1));
      await tester.tapAt(Offset(row.left + 60, row.center.dy));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedKey(), 'r1');
      expect(controller.cursor.value?.column, 'amount');
      // The range's end scrolls out of view.
      horizontal.jumpTo(240);
      await tester.pump();

      // Up reaches East's group row; with no row above it the range's end
      // keeps the focus, and shows.
      await key(tester, LogicalKeyboardKey.arrowUp);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(focusedKey(), 'r1');
      expect(controller.cursor.value?.column, 'amount');
      expect(horizontal.offset, lessThanOrEqualTo(120));
    });

    testWidgets('in right-to-left, Left expands and Right collapses', (
      tester,
    ) async {
      await pumpGrouped(tester, table(), direction: TextDirection.rtl);
      final row = tester.getRect(dataRow(1));
      await tester.tapAt(Offset(row.right - 60, row.center.dy));
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedKey(), 'East');
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(toggles, isEmpty);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(toggles, ['East']);
    });

    testWidgets('Shift+Tab, Ctrl+End and the pages from a group row', (
      tester,
    ) async {
      await pumpGrouped(tester, table());
      await tapAmount(tester, 4);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedKey(), 'West');
      // Shift+Tab: the row before's last cell.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await key(tester, LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(focusedKey(), 'r2');
      expect(controller.cursor.value?.column, 'amount');
      // Ctrl+Home: the first row, a group row; Ctrl+End: the last cell.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await key(tester, LogicalKeyboardKey.home);
      expect(focusedKey(), 'East');
      await key(tester, LogicalKeyboardKey.end);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(focusedKey(), 'r3');
      expect(controller.cursor.value?.column, 'amount');
      // Page Up from the last row stops at the group row on top.
      await key(tester, LogicalKeyboardKey.pageUp);
      expect(focusedKey(), 'East');
      await key(tester, LogicalKeyboardKey.pageDown);
      expect(focusedKey(), 'r3');
    });

    testWidgets('a key after a focused group row went goes on from the row '
        'the app focused', (tester) async {
      var entries = _grouped(const {});
      late StateSetter rebuild;
      await pumpGrouped(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable(
              delegate: GroupedRows(entries, keyOf: (e) => e),
              columns: _columns,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              grouping: const MzTableGrouping(),
            );
          },
        ),
      );
      await tapAmount(tester, 4);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedKey(), 'West');
      // The app ungroups and puts the cursor on the row now there.
      rebuild(() => entries = ['r1', 'r2', 'r3']);
      controller.cursor.focusCell(2, 'amount', rowKey: 'r3');
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedKey(), 'r2');
      expect(controller.cursor.value?.column, 'amount');
    });

    testWidgets('the first key focuses the topmost row the view shows, a '
        'stuck group row too: with only collapsed groups, the first group '
        'row', (tester) async {
      // One rule for every first key (st5e ruling 2): East sticks at the
      // top, over West, the first row in view.
      await pumpGrouped(tester, table(collapsedFirst: {'East', 'West'}));
      // Tab brings the focus into the table, no cell focused.
      await key(tester, LogicalKeyboardKey.tab);
      expect(controller.cursor.value, isNull);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'East');
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(toggles, ['East']);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'r1');
      expect(controller.cursor.value?.column, 'region');
    });

    testWidgets('scrolled into a group, the first key focuses its stuck '
        'group row', (tester) async {
      final v = ScrollController();
      addTearDown(v.dispose);
      final entries = <Object?>[
        tableGroup('G', count: 40),
        for (var i = 0; i < 40; i++) 'g$i',
        tableGroup('H', count: 40),
        for (var i = 0; i < 40; i++) 'h$i',
      ];
      await pumpGrouped(
        tester,
        MzTable(
          delegate: GroupedRows(entries, keyOf: (e) => e),
          columns: _columns,
          controller: controller,
          header: null,
          navigation: const MzTableNavigation.cells(),
          verticalDetails: ScrollableDetails.vertical(controller: v),
          grouping: const MzTableGrouping(),
        ),
      );
      v.jumpTo(400);
      await tester.pump();
      // Tab brings the focus into the table, no cell focused.
      await key(tester, LogicalKeyboardKey.tab);
      expect(controller.cursor.value, isNull);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'G');
    });

    testWidgets('cells the keys skip: group rows still take the focus', (
      tester,
    ) async {
      // The region column has no width: no key stops in it.
      await pumpGrouped(
        tester,
        table(
          columns: [
            MzColumn(
              id: 'region',
              width: const MzColumnWidth.fixed(0),
              text: (i) => '$i',
            ),
            _columns[1],
          ],
        ),
      );
      final row = tester.getRect(dataRow(4));
      await tester.tapAt(Offset(row.left + 60, row.center.dy));
      await tester.pump();
      expect(focusedKey(), 'r3');
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedKey(), 'West');
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedKey(), 'r2');
      expect(controller.cursor.value?.column, 'amount');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await key(tester, LogicalKeyboardKey.home);
      expect(focusedKey(), 'East');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      // Down from the group row: the first cell a key stops at.
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'r1');
      expect(controller.cursor.value?.column, 'amount');
    });

    testWidgets('row focus: group rows between the rows', (tester) async {
      await pumpGrouped(
        tester,
        table(navigation: const MzTableNavigation.rows()),
      );
      await tapAmount(tester, 4);
      expect(focusedKey(), 'r3');
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedKey(), 'West');
      expect(
        rowsOf(tester, role: MzTableRowRole.group).last.debugRowFocused,
        isTrue,
      );
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'r3');
    });

    group('custom rows take no focus', () {
      final entries = <Object?>[
        tableGroup('East', columnId: 'name'),
        'a',
        const Custom('more of East'),
        tableGroup('West', columnId: 'name'),
        'b',
      ];

      Future<void> pump(WidgetTester tester, List<Object?> entries) =>
          pumpGrouped(
            tester,
            MzTable(
              controller: controller,
              header: null,
              columns: [
                MzColumn(
                  id: 'name',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => '${entries[i]}',
                ),
              ],
              navigation: const MzTableNavigation.rows(),
              delegate: GroupedRows(entries, keyOf: (e) => e),
              grouping: const MzTableGrouping(pinned: false),
            ),
          );

      Future<void> focusRow(WidgetTester tester, int index) async {
        await tester.tapAt(Offset(60, index * 40 + 20));
        await tester.pump();
      }

      testWidgets('Down passes over a custom row', (tester) async {
        await pump(tester, entries);
        await focusRow(tester, 1);
        await key(tester, LogicalKeyboardKey.arrowDown);
        expect(focusedKey(), 'West');
        await key(tester, LogicalKeyboardKey.arrowUp);
        expect(focusedKey(), 'a');
      });

      testWidgets('a load-more row at the end takes no focus', (tester) async {
        await pump(tester, entries.sublist(0, 3));
        await focusRow(tester, 1);
        await key(tester, LogicalKeyboardKey.arrowDown);
        expect(focusedKey(), 'a');
        await focusRow(tester, 0);
        expect(focusedKey(), 'East');
        await key(tester, LogicalKeyboardKey.end);
        expect(focusedKey(), 'a');
      });
    });
  });

  group('mz table grouping semantics', () {
    testWidgets('a group row expands and collapses by semantics', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        final toggled = <Object>[];
        final entries = <Object?>[
          _group('g0', collapsed: false),
          _a,
          _group('g1', collapsed: true),
        ];
        await _pump(
          tester,
          MzTable(
            delegate: GroupedRows(entries, keyOf: (r) => (r! as _Row).id),
            columns: _m1Columns(entries),
            grouping: MzTableGrouping(
              onExpansionChanged: (change) => toggled.add(change.key),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final open = _row(0)!;
        final openData = open.getSemanticsData();
        expect(_expanded(openData), isTrue);
        expect(openData.hasAction(SemanticsAction.collapse), isTrue);
        expect(openData.hasAction(SemanticsAction.expand), isFalse);
        final shut = _row(2)!;
        expect(
          shut.getSemanticsData().hasAction(SemanticsAction.expand),
          isTrue,
        );
        expect(
          shut.getSemanticsData().hasAction(SemanticsAction.collapse),
          isFalse,
        );

        // The label cell and the aggregate cell; no node for Name, which
        // shows nothing on a group row.
        final cells = _cellsOf(open);
        expect(cells.map((c) => c.label), [
          startsWith('G0 (1)'),
          '1',
        ], reason: '${cells.map((c) => '"${c.label}" "${c.hint}"')}');
        expect(cells.first.hint, isNot(contains('Id')));
        // The row's place and state are the row node's, said once: the label
        // cell repeats neither.
        expect(cells.first.hint, isNot(contains('1 of 3')));
        expect(cells.first.label, isNot(contains('expanded')));

        // A data row keeps a node for every cell, and no toggle.
        final item = _row(1)!;
        final itemCells = _cellsOf(item);
        expect(itemCells, hasLength(3));
        // The aggregate cell reads as the Qty cell of a data row does: its
        // column and place, in a hint, as legacy said (its column is also
        // the table's column header, §2.17).
        expect(cells.last.hint, 'Qty, row 1 of 3, column 3 of 3');
        expect(itemCells.last.hint, 'Qty, row 2 of 3, column 3 of 3');
        expect(
          item.getSemanticsData().hasAction(SemanticsAction.collapse),
          isFalse,
        );

        RendererBinding.instance.renderViews.first.owner!.semanticsOwner!
          ..performAction(open.id, SemanticsAction.collapse)
          ..performAction(shut.id, SemanticsAction.expand);
        expect(toggled, ['g0', 'g1']);
      });
    });

    testWidgets('a tree branch expands and collapses by semantics', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        final toggled = <Object>[];
        const nodes = {
          'a': MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          'b': MzTreeNode(depth: 1, hasChildren: true, expanded: false),
        };
        final entries = <Object?>[_a, _b];
        await _pump(
          tester,
          MzTable(
            delegate: GroupedRows(
              entries,
              keyOf: (r) => (r! as _Row).id,
              tree: (r) => nodes[(r! as _Row).id],
            ),
            columns: _m1Columns(entries),
            tree: MzTableTree(
              onExpansionChanged: (change) => toggled.add(change.key),
            ),
          ),
        );
        final open = _row(0)!;
        final shut = _row(1)!;
        expect(
          open.getSemanticsData().hasAction(SemanticsAction.collapse),
          isTrue,
        );
        expect(
          shut.getSemanticsData().hasAction(SemanticsAction.expand),
          isTrue,
        );
        RendererBinding.instance.renderViews.first.owner!.semanticsOwner!
          ..performAction(open.id, SemanticsAction.collapse)
          ..performAction(shut.id, SemanticsAction.expand);
        expect(toggled, ['a', 'b']);
      });
    });

    testWidgets('a row with a detail area opens it by semantics', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        var expanded = <Object>{};
        final entries = <Object?>[_a, _b];
        await _pump(
          tester,
          // The app owns the open detail rows.
          StatefulBuilder(
            builder: (context, setState) => MzTable(
              delegate: GroupedRows(entries, keyOf: (r) => (r! as _Row).id),
              columns: _m1Columns(entries),
              rowDetails: MzRowDetails(
                expanded: expanded,
                onExpansionChanged: (change) =>
                    setState(() => expanded = change.applyTo(expanded)),
                builder: (_, index) => SizedBox(
                  height: 40,
                  child: Text('detail ${(entries[index]! as _Row).id}'),
                ),
              ),
            ),
          ),
        );
        final row = _row(0)!;
        expect(
          row.getSemanticsData().hasAction(SemanticsAction.expand),
          isTrue,
        );
        RendererBinding.instance.renderViews.first.owner!.semanticsOwner!
            .performAction(row.id, SemanticsAction.expand);
        await tester.pump();
        expect(expanded.contains('a'), isTrue);
        expect(find.text('detail a'), findsOneWidget);
        expect(
          _row(0)!.getSemanticsData().hasAction(SemanticsAction.collapse),
          isTrue,
        );
      });
    });

    testWidgets('without onExpansionChanged a group row offers no toggle', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        final entries = <Object?>[_group('g0', collapsed: false), _b];
        await _pump(
          tester,
          MzTable(
            delegate: GroupedRows(entries, keyOf: (r) => (r! as _Row).id),
            columns: _m1Columns(entries),
            grouping: const MzTableGrouping(),
          ),
        );
        final data = _row(0)!.getSemanticsData();
        // It still says whether it is open (Semantics(expanded:)).
        expect(_expanded(data), isTrue);
        expect(data.hasAction(SemanticsAction.collapse), isFalse);
        expect(data.hasAction(SemanticsAction.expand), isFalse);
      });
    });
  });
}

final _columns = <MzColumnNode>[
  MzColumn(
    id: 'region',
    title: 'Region',
    width: const MzColumnWidth.fixed(120),
    text: (i) => i < 3 ? 'East' : 'West',
  ),
  MzColumn(
    id: 'amount',
    title: 'Amount',
    width: const MzColumnWidth.fixed(120),
    text: (i) => '${i * 100}',
  ),
];

/// East (0), 1 (1), 2 (2), West (3), 3 (4); a collapsed group shows no
/// rows.
List<Object?> _grouped(Set<String> collapsed) => [
  tableGroup('East', count: 2, collapsed: collapsed.contains('East')),
  if (!collapsed.contains('East')) ...['r1', 'r2'],
  tableGroup('West', collapsed: collapsed.contains('West')),
  if (!collapsed.contains('West')) 'r3',
];

// --- Helpers from mz_table_grouping_semantics_test.dart ---
typedef _Row = ({String id, String name, int qty});

const ({String id, String name, int qty}) _a = (id: 'a', name: 'Ann', qty: 1);
const ({String id, String name, int qty}) _b = (id: 'b', name: 'Bob', qty: 2);

MzTableGroup _group(String key, {required bool collapsed}) => MzTableGroup(
  key: key,
  columnId: 'name',
  value: key.toUpperCase(),
  depth: 0,
  count: 1,
  collapsed: collapsed,
  aggregates: const {'qty': 1},
);

List<MzColumnNode> _m1Columns(List<Object?> entries) {
  _Row row(int i) => entries[i]! as _Row;
  return [
    MzColumn(
      id: 'id',
      title: 'Id',
      width: const MzColumnWidth.fixed(140),
      text: (i) => row(i).id,
    ),
    MzColumn(
      id: 'name',
      title: 'Name',
      width: const MzColumnWidth.fixed(100),
      text: (i) => row(i).name,
    ),
    MzColumn(
      id: 'qty',
      title: 'Qty',
      width: const MzColumnWidth.fixed(80),
      text: (i) => '${row(i).qty}',
      aggregate: MzAggregate.sum,
    ),
  ];
}

SemanticsNode? _find(bool Function(SemanticsNode node) test) {
  final root = RendererBinding
      .instance
      .renderViews
      .first
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  SemanticsNode? hit;
  bool visit(SemanticsNode node) {
    if (test(node)) {
      hit = node;
      return false;
    }
    node.visitChildren(visit);
    return hit == null;
  }

  visit(root);
  return hit;
}

List<SemanticsData> _cellsOf(SemanticsNode row) {
  final cells = <SemanticsData>[];
  bool visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.hint.isNotEmpty || data.label.isNotEmpty) {
      cells.add(data);
      return true;
    }
    node.visitChildren(visit);
    return true;
  }

  row.visitChildren(visit);
  return cells;
}

/// The node of the data or group row at [index] (the table's rows say
/// their place by index, as a table's row nodes do: §2.17).
SemanticsNode? _row(int index) =>
    _find((n) => n.role == SemanticsRole.row && n.indexInParent == index);

bool _expanded(SemanticsData data) =>
    data.flagsCollection.isExpanded.toBoolOrNull() ?? false;

Future<void> _pump(WidgetTester tester, Widget table) => tester.pumpWidget(
  MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 400, height: 300, child: table),
      ),
    ),
  ),
);
