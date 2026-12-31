import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';

import '../support/edit_harness.dart';
import '../support/fuzz_seeds.dart';
import '../support/table_harness.dart';

void main() {
  group('mz table controller', () {
    test('a reveal without a table completes at once', () async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      expect(controller.hasClients, isFalse);
      await controller.revealCell(3, 'a');
    });

    test('a reveal goes to the attached table', () async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final client = _Client();
      controller.attach(client);
      await controller.revealCell(3, 'a');
      expect(client.reveals, [(3, 'a')]);
      controller.detach(client);
      expect(controller.hasClients, isFalse);
    });

    // Audit 8 L8-8: several tables can show one controller (an
    // AnimatedSwitcher fading one view into another), as several positions
    // attach to one ScrollController; a reveal moves each.
    test('a reveal goes to each attached table', () async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final (a, b) = (_Client(), _Client());
      controller
        ..attach(a)
        ..attach(b);
      await controller.revealCell(3, 'a');
      expect(a.reveals, [(3, 'a')]);
      expect(b.reveals, [(3, 'a')]);
      controller
        ..detach(a)
        ..detach(b);
    });

    test('endEdit commits through the attached table; a refusal keeps the '
        'edit open', () {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      const open = MzCellPosition(row: 0, rowKey: 0, column: 'a', active: true);
      // Without a table it only closes the edit.
      controller.cursor.value = open;
      expect(controller.endEdit(), isTrue);
      expect(controller.cursor.value?.active, isFalse);
      final client = _Client()..refuses = 'Bad';
      controller
        ..attach(client)
        ..cursor.value = open;
      expect(controller.endEdit(), isFalse);
      expect(controller.cursor.value?.active, isTrue);
      expect(client.commits, 1);
      // Cancel commits nothing.
      expect(controller.endEdit(cancel: true), isTrue);
      expect(controller.cursor.value?.active, isFalse);
      expect(client.commits, 1);
      controller.detach(client);
    });

    test('a filter draft per column, kept', () {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      expect(controller.filterDraft('a'), same(controller.filterDraft('a')));
      expect(
        controller.filterDraft('a'),
        isNot(same(controller.filterDraft('b'))),
      );
    });

    testWidgets("the table attaches the app's controller, and moves to a new "
        'one', (tester) async {
      final first = MzTableController();
      final second = MzTableController();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      Widget table(MzTableController c) => MzTable.builder(
        rowCount: 10,
        columns: testColumns(more: 1),
        controller: c,
        navigation: const MzTableNavigation.cells(),
      );
      await pumpApp(tester, table(first));
      expect(first.hasClients, isTrue);
      await pumpApp(tester, table(second));
      expect(first.hasClients, isFalse);
      expect(second.hasClients, isTrue);
      await pumpApp(tester, const SizedBox());
      expect(second.hasClients, isFalse);
    });

    testWidgets("a table's own controller gives way to one given later", (
      tester,
    ) async {
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 10,
          columns: testColumns(more: 1),
          navigation: const MzTableNavigation.cells(),
        ),
      );
      final given = MzTableController();
      addTearDown(given.dispose);
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 10,
          columns: testColumns(more: 1),
          controller: given,
          navigation: const MzTableNavigation.cells(),
        ),
      );
      expect(given.hasClients, isTrue);
      given.cursor.focusCell(3, 'name');
      await tester.pump();
      expect(given.client!.rowsInView, isNotNull);
    });

    testWidgets(
      'switching controller null -> external while reparenting tableNode '
      '(toggling selection/tooltips/filtering) does not touch disposed cursor',
      (tester) async {
        final external = MzTableController();
        addTearDown(external.dispose);

        Widget buildTable({
          MzTableController? controller,
          MzTableSelection? selection,
          MzCellTooltips? tooltips,
          MzTableFiltering? filtering,
        }) => MzTable.builder(
          rowCount: 6,
          rowKey: (i) => i,
          columns: testColumns(more: 1),
          itemExtent: 36,
          controller: controller,
          selection: selection,
          tooltips: tooltips,
          filtering: filtering,
        );

        // Start with selection on and controller: null (rows hold non-null
        // cursorMarks bound to marksListenable), hover, then swap to external
        // controller + tooltips + filtering in the same rebuild, reparenting
        // tableNodeKey and re-attaching RenderMzTableNode and RenderMzTableRow.
        await pumpApp(
          tester,
          buildTable(selection: const MzTableSelection.cells()),
        );
        final own = _shown(tester)!;
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer();
        await mouse.moveTo(cellRect(tester, dataRow(0), 'name')!.center);
        await tester.pump();

        await pumpApp(
          tester,
          buildTable(
            controller: external,
            selection: const MzTableSelection.cells(),
            tooltips: const MzCellTooltips(),
            filtering: MzTableFiltering(onChanged: (_) {}),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(external.hasClients, isTrue);
        expect(() => own.cursor.addListener(() {}), throwsFlutterError);

        // Cursor and range updates on the external controller drive repaints.
        external.cursor.focusCell(2, 'name', rowKey: 2);
        external.range.setRange(const MzCellRange(0, 'name', 1, 'name'));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Toggle selection & tooltips back off (exercises range listener
        // detach and reparenting out of ValueListenableBuilder), then back to
        // controller: null -> external from bare state.
        await pumpApp(tester, buildTable(controller: external));
        expect(tester.takeException(), isNull);
        expect(external.hasClients, isTrue);
        await pumpApp(tester, buildTable());
        await pumpApp(
          tester,
          buildTable(
            controller: external,
            selection: const MzTableSelection.cells(),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(external.hasClients, isTrue);
      },
    );

    testWidgets('setting the cursor from code reports nothing', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final events = <Object>[];
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 10,
          columns: testColumns(more: 1),
          controller: controller,
          navigation: MzTableNavigation.cells(
            onCursorChanged: events.add,
            onCursorPastEnd: events.add,
            onCellActivate: events.add,
          ),
        ),
      );
      controller.cursor.focusCell(2, 'name');
      unawaited(controller.revealCell(2, 'name'));
      await tester.pumpAndSettle();
      expect(events, isEmpty);
    });
    // Ported from test/legacy/core/mz_table_controller_test.dart: the app
    // moves the keyboard focus with the table's FocusNode, as with a
    // TextField's; the controller holds the cursor.
    testWidgets('the focus node gives the table the key focus on its focused '
        'row', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final node = FocusNode(debugLabel: 'MzSliverTable');
      addTearDown(node.dispose);
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 10,
          rowKey: (i) => 'r$i',
          indexOfRowKey: (key) => int.parse((key as String).substring(1)),
          columns: testColumns(more: 1),
          controller: controller,
          focusNode: node,
          navigation: const MzTableNavigation.rows(),
        ),
      );
      controller.cursor.focusCell(3, null);
      node.requestFocus();
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, same(node));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(controller.cursor.value?.row, 4);
      // Focused already: nothing changes.
      node.requestFocus();
      await tester.pump();
      expect(controller.cursor.value?.row, 4);
    });

    // Ported from test/legacy/core/mz_table_controller_test.dart.
    test('MzTableGroup compares by value', () {
      MzTableGroup group({int count = 2}) => MzTableGroup(
        key: 'g',
        columnId: 'c',
        value: 1,
        depth: 0,
        count: count,
        collapsed: false,
      );
      expect(group(), group());
      expect(group().hashCode, group().hashCode);
      expect(group(), isNot(group(count: 3)));
    });
  });

  group('default', () {
    testWidgets('a table without the column keeps its own controller', (
      tester,
    ) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: MzDefaultTableController(
              controller: c,
              columnId: 'other',
              child: MzTable.builder(
                rowCount: 3,
                columns: [MzColumn(id: 'a', text: (row) => 'a$row')],
              ),
            ),
          ),
        ),
      );
      expect(_shown(tester), isNotNull);
      expect(_shown(tester), isNot(same(c)));
      expect(c.hasClients, isFalse);
    });

    testWidgets('a table given no controller shows the default one', (
      tester,
    ) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(given: c));
      expect(_shown(tester), same(c));
      expect(c.hasClients, isTrue);
    });

    testWidgets("the app's controller wins over the default one", (
      tester,
    ) async {
      final given = MzTableController();
      final mine = MzTableController();
      addTearDown(given.dispose);
      addTearDown(mine.dispose);
      await tester.pumpWidget(_app(given: given, controller: mine));
      expect(_shown(tester), same(mine));
      expect(given.hasClients, isFalse);
    });

    testWidgets('a null default leaves the table its own', (tester) async {
      await tester.pumpWidget(_app(given: null));
      final own = _shown(tester);
      expect(own, isNotNull);
      expect(own!.hasClients, isTrue);
    });

    testWidgets('a new default moves the table to it, and an own controller '
        'goes', (tester) async {
      final first = MzTableController();
      final second = MzTableController();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      const key = ValueKey('table');
      await tester.pumpWidget(_app(given: null, key: key));
      final own = _shown(tester)!;
      await tester.pumpWidget(_app(given: first, key: key));
      expect(_shown(tester), same(first));
      expect(
        () => own.cursor.addListener(() {}),
        throwsFlutterError,
        reason: "the table's own controller is disposed",
      );
      await tester.pumpWidget(_app(given: second, key: key));
      expect(_shown(tester), same(second));
      expect(first.hasClients, isFalse);
      expect(second.hasClients, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(second.hasClients, isFalse);
      expect(
        () => second.cursor.addListener(() {}),
        returnsNormally,
        reason: 'the table never disposes the default controller',
      );
    });

    // Rule A2: the default controller is not the app's.
    testWidgets('the default controller drops a draft whose column the app '
        "hides, as the table's own does", (tester) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(given: c));
      await _type(tester);
      await tester.pumpWidget(_app(given: c, hideB: true));
      expect(editorField, findsNothing);
      await tester.pumpWidget(_app(given: c));
      await tester.pump();
      expect(editorField, findsNothing, reason: 'the draft was dropped');
      expect(c.draft.text, isNull);
    });

    testWidgets("the app's controller keeps it", (tester) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(given: null, controller: c));
      await _type(tester);
      await tester.pumpWidget(_app(given: null, controller: c, hideB: true));
      expect(editorField, findsNothing);
      expect(c.draft.text?.text, 'half');
    });

    // The assert throws as the table mounts, which leaves it half built and
    // never disposed: this test alone does not track leaks.
    testWidgets(
      'the default controller passed to the table as well is '
      'caught',
      experimentalLeakTesting: LeakTesting.settings.withIgnoredAll(),
      (tester) async {
        final c = MzTableController();
        addTearDown(c.dispose);
        await tester.pumpWidget(_app(given: c, controller: c));
        expect(
          tester.takeException(),
          isA<AssertionError>().having(
            (e) => e.message,
            'message',
            contains('give the table no controller'),
          ),
        );
      },
    );
  });

  group('drafts', () {
    testWidgets('A8C-4: endEdit(cancel: true) drops the draft', (tester) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_Host(controller: c));
      await tapCell(tester, 1, 'b');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await typeInEditor(tester, 'cancel me');
      expect(c.endEdit(cancel: true), isTrue);
      await tester.pump();
      expect(editorField, findsNothing);
      expect(
        c.draft.cell,
        isNull,
        reason: 'endEdit doc: "With cancel the edit closes and the draft goes"',
      );
      // Code opens the same cell again: it starts from the cell's value.
      c.cursor.value = c.cursor.value!.copyWith(active: true);
      await tester.pump();
      await tester.pump();
      expect(editorText(tester), 'b1', reason: 'not the cancelled text');
    });

    testWidgets('the app clearing the active flag drops the draft too', (
      tester,
    ) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_Host(controller: c));
      await tapCell(tester, 1, 'b');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await typeInEditor(tester, 'cancel me');
      c.cursor.value = c.cursor.value!.copyWith(active: false);
      expect(c.draft.cell, isNull, reason: 'at once, not at the next build');
      await tester.pump();
      c.cursor.value = c.cursor.value!.copyWith(active: true);
      await tester.pump();
      await tester.pump();
      expect(editorText(tester), 'b1');
    });

    testWidgets('a draft left by endEdit(cancel: true) with no table goes as '
        'a table takes the controller', (tester) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_Host(controller: c));
      await tapCell(tester, 1, 'b');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await typeInEditor(tester, 'cancel me');
      await tester.pumpWidget(const SizedBox());
      expect(c.hasClients, isFalse);
      c.cursor.value = c.cursor.value!.copyWith(active: false);
      expect(c.draft.cell, isNotNull, reason: 'no table follows it');
      await tester.pumpWidget(_Host(controller: c));
      expect(c.draft.cell, isNull);
    });

    testWidgets("A8C-5: the app's controller keeps a filter draft whose "
        'column leaves, and the table never disposes what it handed out', (
      tester,
    ) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_Host(controller: c, filters: true));
      final host = tester.state<_HostState>(find.byType(_Host));
      // The app holds the draft of column b (public API).
      final draft = c.filterDraft('b')..text = 'x';
      await tester.pump();
      host.update(() => host.columnIds = ['a', 'c']);
      await tester.pump();
      // The app still uses the controller it was given.
      expect(() => draft.addListener(() {}), returnsNormally);
      host.update(() => host.columnIds = ['a', 'b', 'c']);
      await tester.pump();
      expect(
        c.filterDraft('b').text,
        'x',
        reason: 'contract: dropped unless the app holds the controller',
      );
    });

    testWidgets('gx4 N4: a click on another cell while the edited row is '
        'gone from the view drops the draft', (tester) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_Host(controller: c));
      final host = tester.state<_HostState>(find.byType(_Host));
      await tapCell(tester, 1, 'b');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await typeInEditor(tester, 'typed');
      // The app swaps its records for as many others: the edited one is
      // gone, its editor with it.
      host.update(() => host.ids = [for (var i = 10; i < 16; i++) i]);
      await tester.pump();
      await tapCell(tester, 3, 'a');
      expect(c.cursor.value?.active, isFalse);
      expect(c.draft.cell, isNull, reason: 'the cursor is not active');
      c.cursor.value = c.cursor.value!.copyWith(active: true);
      await tester.pump();
      await tester.pump();
      expect(editorText(tester), 'a13', reason: 'a new edit starts clean');
    });

    testWidgets("endEdit() with the edit's column gone closes the edit and "
        'drops the draft', (tester) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_Host(controller: c));
      final host = tester.state<_HostState>(find.byType(_Host));
      await tapCell(tester, 1, 'b');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await typeInEditor(tester, 'typed');
      host.update(() => host.columnIds = ['a', 'c']);
      await tester.pump();
      c.endEdit();
      await tester.pump();
      expect(c.cursor.value?.active, isNot(isTrue));
      expect(c.draft.cell, isNull, reason: 'the cursor is not active');
      host.update(() => host.columnIds = ['a', 'b', 'c']);
      await tester.pump();
      c.cursor.value = c.cursor.value!.copyWith(column: 'b', active: true);
      await tester.pump();
      await tester.pump();
      expect(editorText(tester), 'b1', reason: 'not the typed text');
    });
  });

  group('reveal', () {
    late MzTableController controller;
    late int count;
    late StateSetter update;

    setUp(() {
      controller = MzTableController();
      count = 50;
    });
    tearDown(() => controller.dispose());

    Widget table({bool Function()? reveal}) => MaterialApp(
      home: Material(
        child: SizedBox(
          width: 400,
          height: 240,
          child: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              if (reveal?.call() ?? false) {
                unawaited(controller.revealCell(count - 1, 'value'));
              }
              return MzTableTheme.merge(
                data: const MzTableThemeData(dataRowHeight: 40),
                child: MzTable.builder(
                  rowCount: count,
                  rowKey: (i) => i,
                  indexOfRowKey: (key) => key as int,
                  controller: controller,
                  columns: _columns,
                ),
              );
            },
          ),
        ),
      ),
    );

    testWidgets('a row added in the same callback is revealed', (tester) async {
      await tester.pumpWidget(table());
      update(() => count = 52);
      unawaited(controller.revealCell(51, 'value'));
      await tester.pumpAndSettle();
      expect(_rows(tester).pixels, greaterThan(0));
      expect(_rows(tester).pixels, _rows(tester).maxScrollExtent);
    });

    testWidgets('with an alignment', (tester) async {
      await tester.pumpWidget(table());
      update(() => count = 100);
      unawaited(controller.revealCell(70, 'value', alignment: 0));
      await tester.pumpAndSettle();
      // Row 70 at the top of the rows, under the 40 px header.
      expect(_rows(tester).pixels, 70 * 40);
    });

    // Asked from a build above the table that gives it the row (a builder
    // that adds a row and reveals it): kept for the table's build, as from
    // a callback.
    testWidgets('a row added and revealed in a build above is revealed', (
      tester,
    ) async {
      var reveal = false;
      await tester.pumpWidget(table(reveal: () => reveal));
      update(() {
        reveal = true;
        count = 52;
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_rows(tester).pixels, greaterThan(0));
      expect(_rows(tester).pixels, _rows(tester).maxScrollExtent);
    });

    testWidgets('a row that never comes is not revealed', (tester) async {
      await tester.pumpWidget(table());
      unawaited(controller.revealCell(80, 'value'));
      await tester.pumpAndSettle();
      expect(_rows(tester).pixels, 0);
      // Nor later, when the rows grow.
      update(() => count = 100);
      await tester.pumpAndSettle();
      expect(_rows(tester).pixels, 0);
    });

    // The reveal kept for the table's build runs as the table lays out:
    // there no scroll may start. The rows' own scroll view places the row
    // in that layout, and the enclosing scroll views scroll after it, so
    // none of them tells its listeners during the layout.
    for (final grows in [false, true]) {
      testWidgets('a kept reveal scrolls no enclosing scroll view during '
          'layout${grows ? ' (new rows)' : ''}', (tester) async {
        final outer = ScrollController();
        addTearDown(outer.dispose);
        final told = <SchedulerPhase>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 300,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification.depth == 0) {
                        told.add(SchedulerBinding.instance.schedulerPhase);
                      }
                      return false;
                    },
                    child: CustomScrollView(
                      controller: outer,
                      slivers: [
                        const SliverToBoxAdapter(child: SizedBox(height: 200)),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: 240,
                            child: StatefulBuilder(
                              builder: (context, setState) {
                                update = setState;
                                return MzTableTheme.merge(
                                  data: const MzTableThemeData(
                                    dataRowHeight: 40,
                                  ),
                                  child: MzTable.builder(
                                    rowCount: count,
                                    rowKey: (i) => i,
                                    indexOfRowKey: (key) => key as int,
                                    controller: controller,
                                    columns: _columns,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        const SliverToBoxAdapter(child: SizedBox(height: 400)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(outer.offset, 0);
        // Rows the table has not built with: the reveal waits for its build.
        // Row 4 shows in the table's own scroll view (its last whole row),
        // below the page's view.
        update(() => count = grows ? 60 : 50);
        unawaited(controller.revealCell(4, 'value'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(_rows(tester).pixels, 0);
        // The row shows: the page scrolled, after the layout.
        expect(outer.offset, greaterThan(0));
        expect(told, isNotEmpty);
        expect(told, isNot(contains(SchedulerPhase.persistentCallbacks)));
      });
    }

    testWidgets('swapping the controller of a table with column reorder', (
      tester,
    ) async {
      Widget swapped(MzTableController c) => MaterialApp(
        home: Scaffold(
          body: MzTable.builder(
            rowCount: 2,
            rowKey: (i) => i,
            controller: c,
            columns: _columns,
            columnReordering: MzColumnReordering(onReorder: (_) {}),
            selection: const MzTableSelection.cells(columns: true),
          ),
        ),
      );
      for (var i = 0; i < 3; i++) {
        final c = MzTableController();
        addTearDown(c.dispose);
        await tester.pumpWidget(swapped(c));
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('view', () {
    late MzTableController controller;
    late ScrollController vertical;
    late ScrollController horizontal;

    setUp(() {
      controller = MzTableController();
      vertical = ScrollController();
      horizontal = ScrollController();
    });
    tearDown(() {
      controller.dispose();
      vertical.dispose();
      horizontal.dispose();
    });

    Widget table({MzTableNavigation? navigation, FocusNode? focusNode}) =>
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 600,
                height: 400,
                child: MzTable.builder(
                  rowCount: 100,
                  rowKey: (i) => i,
                  columns: _m5Columns(10),
                  controller: controller,
                  itemExtent: _rowHeight,
                  focusNode: focusNode,
                  navigation: navigation,
                  verticalDetails: ScrollableDetails.vertical(
                    controller: vertical,
                  ),
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: horizontal,
                  ),
                ),
              ),
            ),
          ),
        );

    ({int first, int last})? inView() => controller.client!.rowsInView;

    testWidgets('revealCell and rowsInView', (tester) async {
      await tester.pumpWidget(table());
      await tester.pumpAndSettle();
      // 400 high, under the 48 high header, rows of 30: the last one, 11,
      // partly shown.
      expect(inView(), (first: 0, last: 11));
      unawaited(controller.revealCell(60, 0));
      await tester.pumpAndSettle();
      expect(rowsOf(tester).map((r) => r.index), contains(60));
      expect(inView()!.last, 60);
      expect(vertical.offset, greaterThan(0));

      expect(horizontal.offset, 0);
      unawaited(controller.revealCell(60, 8));
      await tester.pumpAndSettle();
      // Column 8 ends at 900 in a 600 wide table.
      expect(horizontal.offset, 300);
      expect(horizontal.position.maxScrollExtent, 400);

      unawaited(controller.revealCell(2, 0));
      await tester.pumpAndSettle();
      expect(inView()!.first, 2);
      expect(horizontal.offset, 0);
    });

    testWidgets('a find step: revealCell and the cursor move the focused cell '
        'there, and the keys go on from it', (tester) async {
      final moves = <MzCursorChange>[];
      final focus = FocusNode(debugLabel: 'table');
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        table(
          focusNode: focus,
          navigation: MzTableNavigation.cells(onCursorChanged: moves.add),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(cellRect(tester, dataRow(0), 0)!.center);
      await tester.pumpAndSettle();
      moves.clear();
      unawaited(controller.revealCell(70, 7));
      controller.cursor.focusCell(70, 7, rowKey: 70);
      await tester.pumpAndSettle();
      expect(rowsOf(tester).map((r) => r.index), contains(70));
      // A move made by code is not reported (only input is).
      expect(moves, isEmpty);
      expect(controller.cursor.value?.row, 70);
      expect(controller.cursor.value?.column, 7);
      expect(focus.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(moves.last.row, 71);
      expect(moves.last.column, 7);
    });

    // A pinned scroll area whose columns are wider than it scrolls on its
    // own: a reveal scrolls the area, not the body, in either direction.
    for (final rtl in [false, true]) {
      testWidgets('revealCell scrolls a pinned scroll area to its column'
          '${rtl ? ' (rtl)' : ''}', (tester) async {
        MzColumn column(String id, MzColumnPin pin) => MzColumn(
          id: id,
          width: MzColumnWidth.fixed(id.startsWith('f') ? 60 : 100),
          pin: pin,
          text: (row) => '$id$row',
        );
        final area = ScrollController();
        addTearDown(area.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: Material(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 600,
                    height: 400,
                    child: MzTable.builder(
                      rowCount: 5,
                      itemExtent: _rowHeight,
                      controller: controller,
                      columns: [
                        column('a', MzColumnPin.none),
                        column('b', MzColumnPin.none),
                        column('f1', MzColumnPin.trailingScrollArea),
                        column('f2', MzColumnPin.trailingScrollArea),
                      ],
                      pinning: const MzTablePinning(
                        trailingExtent: MzPinExtent.pixels(80),
                      ),
                      horizontalDetails: ScrollableDetails.horizontal(
                        controller: horizontal,
                      ),
                      trailingAreaDetails: ScrollableDetails.horizontal(
                        controller: area,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Two columns of 60 in 80: f2 (60..120) shows whole at the end.
        expect(area.position.viewportDimension, 80);
        expect(area.position.maxScrollExtent, 40);
        unawaited(controller.revealCell(0, 'f2'));
        await tester.pumpAndSettle();
        expect(area.offset, 40);
        unawaited(controller.revealCell(0, 'f1'));
        await tester.pumpAndSettle();
        expect(area.offset, 0);
        expect(horizontal.offset, 0);
      });
    }

    testWidgets(
      'revealCell out-of-range/0-row (#96), rowsInView/rowAtTop bounds (#97), '
      'endEdit single-commit & unmount-safe (#99), dispose clears filterDrafts '
      '(#11), and diagnostics',
      (tester) async {
        final ctrl = MzTableController();
        ctrl.filterDraft('a').text = 'x';
        expect(ctrl.filterDraft('a').text, 'x');

        // 0-row table with header: rowsInView/rowAtTop are null; revealCell(0) safe.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 200,
                child: MzTable.builder(
                  controller: ctrl,
                  rowCount: 0,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(100),
                      text: (_) => '',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final view0 =
            tester.state(find.byType(MzSliverTable)) as MzTableViewClient;
        expect(view0.rowsInView, isNull);
        expect(view0.rowAtTop, isNull);
        unawaited(ctrl.revealCell(0, 'a'));
        unawaited(ctrl.revealCell(-1, 'a'));
        await tester.pumpAndSettle();

        // 5-row table with footer: rowsInView.last is 4 (not footer slot 5),
        // revealCell(5, 'a') is out-of-range no-op.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 400,
                child: MzTable.builder(
                  controller: ctrl,
                  rowCount: 5,
                  rowKey: (i) => i,
                  footer: MzTableFooter(cellBuilder: (_, _) => const Text('F')),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'r$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final view5 =
            tester.state(find.byType(MzSliverTable)) as MzTableViewClient;
        expect(view5.rowsInView?.last, 4);
        expect(view5.rowAtTop, 0);
        unawaited(ctrl.revealCell(5, 'a'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Two tables sharing one controller: endEdit commits once and
        // survives unmount (#99).
        var showTables = true;
        var commits = 0;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  if (!showTables) return const SizedBox.shrink();
                  Widget makeTable() => SizedBox(
                    width: 300,
                    height: 150,
                    child: MzTable.builder(
                      controller: ctrl,
                      rowCount: 2,
                      rowKey: (i) => i,
                      editing: MzTableEditing(
                        onEdit: (_) {
                          commits++;
                          rebuild(() => showTables = false);
                        },
                      ),
                      columns: [
                        MzColumn(
                          id: 'a',
                          title: 'A',
                          width: const MzColumnWidth.fixed(100),
                          text: (i) => 'v$i',
                          editor: textEditor,
                        ),
                      ],
                    ),
                  );
                  return Column(children: [makeTable(), makeTable()]);
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Start editing in first table, then call controller.endEdit().
        await tester.tap(find.byType(MzTable).first);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        await tester.pump();
        ctrl.endEdit();
        await tester.pump();
        await tester.pump();
        expect(commits, lessThanOrEqualTo(1));
        expect(tester.takeException(), isNull);

        // Exercise controller toString, madeFilterDraft, and
        // MzDefaultTableController diagnostics (#11 P2 #9).
        expect(ctrl.toString(), contains('MzTableController'));
        expect(ctrl.madeFilterDraft('b'), isNull);
        final draft = ctrl.filterDraft('b');
        expect(ctrl.madeFilterDraft('b'), same(draft));
        expect(
          MzDefaultTableController(
            controller: ctrl,
            columnId: 'a',
            child: const SizedBox.shrink(),
          ).toDiagnosticsNode().toStringDeep(),
          contains('controller'),
        );

        // Disposing controller clears _filterDrafts cleanly (#11 P2 #9).
        ctrl.dispose();
        expect(ctrl.madeFilterDraft('b'), isNull);
      },
    );

    test('isDisposed reflects lifecycle across single and double dispose', () {
      final ctrl = MzTableController();
      expect(ctrl.isDisposed, isFalse);

      ctrl.dispose();
      expect(ctrl.isDisposed, isTrue);
      expect(() => ctrl.range, throwsStateError);
      expect(() => ctrl.draft, throwsStateError);
      expect(() => ctrl.filterDraft('a'), throwsStateError);
      expect(ctrl.endEdit(), isTrue);

      // Second dispose is idempotent and keeps isDisposed true.
      ctrl.dispose();
      expect(ctrl.isDisposed, isTrue);
    });

    test('columnPlan is null when detached or disposed, and prefers the most '
        'recently attached client', () {
      final ctrl = MzTableController();
      expect(ctrl.columnPlan, isNull);

      final planA = MzColumnPlan(const [MzColumn(id: 'a')]);
      final planB = MzColumnPlan(const [MzColumn(id: 'b')]);
      final clientA = _Client()..activeColumnPlan = planA;
      final clientB = _Client()..activeColumnPlan = planB;

      ctrl.attach(clientA);
      expect(ctrl.columnPlan, same(planA));

      ctrl.attach(clientB);
      expect(ctrl.columnPlan, same(planB));

      clientB.activeColumnPlan = null;
      expect(ctrl.columnPlan, same(planA));

      ctrl
        ..detach(clientB)
        ..detach(clientA);
      expect(ctrl.columnPlan, isNull);

      ctrl
        ..attach(clientA)
        ..dispose();
      expect(ctrl.columnPlan, isNull);
    });

    testWidgets('columnPlan reflects the mounted table plan and updates with '
        'column changes and unmount', (tester) async {
      final ctrl = MzTableController();
      addTearDown(ctrl.dispose);
      expect(ctrl.columnPlan, isNull);

      final hostKey = GlobalKey<_HostState>();
      await pumpApp(tester, _Host(key: hostKey, controller: ctrl));

      final initialPlan = ctrl.columnPlan;
      expect(initialPlan, isNotNull);
      expect(initialPlan!.leaves.map((c) => c.id).toList(), const [
        'a',
        'b',
        'c',
      ]);
      expect(
        initialPlan,
        same(MzSliverTable.planOf(tester.element(dataRow(0)))),
      );

      // Updating columns updates the exposed columnPlan.
      hostKey.currentState!.update(() {
        hostKey.currentState!.columnIds = ['c', 'a'];
      });
      await tester.pump();

      final updatedPlan = ctrl.columnPlan;
      expect(updatedPlan, isNotNull);
      expect(updatedPlan, isNot(same(initialPlan)));
      expect(updatedPlan!.leaves.map((c) => c.id).toList(), const ['c', 'a']);

      // Unmounting clears columnPlan back to null.
      await pumpApp(tester, const SizedBox());
      expect(ctrl.columnPlan, isNull);
    });
  });

  group('the cursor and the ranges of two tables on one controller', () {
    late MzTableController controller;
    late List<List<String>> tables;
    setUp(() {
      controller = MzTableController();
      tables = [
        for (final name in ['a', 'b']) [for (var i = 0; i < 8; i++) '$name$i'],
      ];
    });
    tearDown(() => controller.dispose());

    /// Selects from row [from] of [table] to row [to], by a tap and the keys.
    Future<void> select(
      WidgetTester tester,
      int table,
      int from,
      int to,
    ) async {
      final view = tester.state(
        find.byType(MzSliverTable).at(table),
      ) as MzTableViewClient;
      await tester.tapAt(view.cellRect(from, 'id')!.center);
      await tester.pump(kDoubleTapTimeout);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      for (var i = from; i != to; i += (to - from).sign) {
        await tester.sendKeyEvent(
          to > from ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowUp,
        );
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(controller.range.ranges, [MzCellRange(from, 'id', to, 'id')]);
    }

    for (final indexed in [true, false]) {
      for (final seed in fuzzSeeds(15)) {
        testWidgets('are at their rows whichever table changes '
            '(indexed: $indexed, seed $seed)', (tester) async {
          final random = math.Random(seed);
          Future<void> pump() =>
              pumpApp(tester, _tables(controller, tables, indexed: indexed));
          await pump();
          final its = random.nextInt(2);
          final rows = tables[its];
          final (from, to) = (random.nextInt(8), random.nextInt(8));
          final (anchor, focus) = (rows[from], rows[to]);
          await select(tester, its, from, to);
          final cursor = controller.cursor.value!.rowKey;

          for (var step = 0; step < 6; step++) {
            // Rows come above the others, and go again.
            final table = tables[random.nextInt(2)];
            if (random.nextBool()) {
              table.insert(0, '${table.last[0]}${10 + step}');
            } else if (table.first.length > 2) {
              table.removeAt(0);
            }
            await pump();
            expect(controller.range.ranges, [
              MzCellRange(
                rows.indexOf(anchor),
                'id',
                rows.indexOf(focus),
                'id',
              ),
            ], reason: 'step $step: $tables');
            expect(controller.cursor.value?.rowKey, cursor);
          }

          rows.remove(anchor);
          await pump();
          expect(controller.range.ranges, [
            const MzCellRange.cell(-1, 'id'),
          ], reason: 'the row is in no table any more');
        });
      }
    }

    testWidgets('keep the columns of theirs as the other moves its own', (
      tester,
    ) async {
      const ids = ['id', 'x', 'y'];
      await pumpApp(tester, _tables(controller, tables));
      await select(tester, 0, 1, 1);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      const range = MzCellRange(1, 'id', 1, 'x');
      expect(controller.range.ranges, [range]);
      const moved = ['id', 'y', 'x'];
      await pumpApp(
        tester,
        _tables(controller, tables, columns: const [ids, moved]),
      );
      expect(controller.range.ranges, [range]);
      await pumpApp(
        tester,
        _tables(controller, tables, columns: const [moved, moved]),
      );
      expect(controller.range.ranges, const [
        MzCellRange.cell(1, 'id'),
        MzCellRange.cell(1, 'x'),
      ], reason: 'the control: its own table moves them');
    });

    testWidgets('go to the table that stays when theirs is gone', (
      tester,
    ) async {
      await pumpApp(tester, _tables(controller, tables));
      await select(tester, 0, 2, 3);
      final [first, second] = tables;
      await pumpApp(tester, _tables(controller, [second]));
      expect(controller.range.ranges, const [MzCellRange(2, 'id', 3, 'id')]);
      // It shows the rows of the first one now.
      second
        ..clear()
        ..addAll(['b9', ...first]);
      await pumpApp(tester, _tables(controller, [second]));
      expect(controller.range.ranges, const [MzCellRange(3, 'id', 4, 'id')]);
      expect(controller.cursor.value?.rowKey, 'a3');
      second.remove('a3');
      await pumpApp(tester, _tables(controller, [second]));
      expect(controller.range.ranges, const [MzCellRange.cell(3, 'id')]);
    });

    // What is selected now is on rows of the table it is selected in, whatever
    // was selected in the other one.
    for (final to in [2, 4]) {
      for (final isReplaced in [false, true]) {
        testWidgets('are those of the table the user is in, from row 2 to $to '
            '(${isReplaced ? 'in place of' : 'beside'} the other one)', (
          tester,
        ) async {
          await pumpApp(tester, _tables(controller, tables));
          await select(tester, 0, 2, 3);
          if (isReplaced) {
            tables.removeAt(0);
            await pumpApp(tester, _tables(controller, tables));
          }
          await select(tester, tables.length - 1, 2, to);
          expect(controller.cursor.value?.rowKey, 'b$to');
          tables.last.insert(0, 'b9');
          await pumpApp(tester, _tables(controller, tables));
          expect(controller.range.ranges, [MzCellRange(3, 'id', to + 1, 'id')]);
          expect(controller.cursor.value?.rowKey, 'b$to');
        });
      }
    }

    testWidgets('are those of the table the user is in when they share the '
        'rows', (tester) async {
      Future<void> pump() => pumpApp(
        tester,
        Column(
          children: [
            for (final (table, rows) in tables.indexed)
              SizedBox(
                key: ValueKey(table),
                height: 280,
                child: _tables(controller, [rows]),
              ),
          ],
        ),
      );
      tables = [
        for (var table = 0; table < 2; table++)
          [for (var i = 0; i < 8; i++) 'a$i'],
      ];
      await pump();
      await select(tester, 0, 2, 2);
      await select(tester, 1, 2, 2);
      tables.last.insert(0, 'a9');
      await pump();
      expect(controller.range.ranges, const [MzCellRange.cell(3, 'id')]);
      expect(controller.cursor.value?.rowKey, 'a2');
      tables.last.remove('a2');
      await pump();
      expect(controller.range.ranges, const [MzCellRange.cell(-1, 'id')]);
      expect(controller.cursor.value?.rowKey, 'a1', reason: 'the next one');
    });

    testWidgets('are all of the table the user adds one in', (tester) async {
      await pumpApp(tester, _tables(controller, tables));
      await select(tester, 0, 1, 2);
      final view =
          tester.state(find.byType(MzSliverTable).last) as MzTableViewClient;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(view.cellRect(5, 'id')!.center);
      await tester.pump(kDoubleTapTimeout);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(controller.range.ranges, const [
        MzCellRange(1, 'id', 2, 'id'),
        MzCellRange.cell(5, 'id'),
      ]);
      tables.last.insert(0, 'b9');
      await pumpApp(tester, _tables(controller, tables));
      expect(controller.range.ranges, const [
        MzCellRange(2, 'id', 3, 'id'),
        MzCellRange.cell(6, 'id'),
      ]);
    });

    for (final its in [0, 1]) {
      testWidgets('are all of the table they are in when code adds one '
          '(table $its)', (tester) async {
        await pumpApp(tester, _tables(controller, tables));
        await select(tester, its, 1, 2);
        final ranges = controller.range;
        ranges.setRanges([...ranges.ranges, const MzCellRange.cell(5, 'id')]);
        await pumpApp(tester, _tables(controller, tables));
        tables[1 - its].removeAt(0);
        await pumpApp(tester, _tables(controller, tables));
        tables[its].insert(0, '${tables[its].first[0]}9');
        await pumpApp(tester, _tables(controller, tables));
        expect(ranges.ranges, const [
          MzCellRange(2, 'id', 3, 'id'),
          MzCellRange.cell(6, 'id'),
        ]);
      });
    }

    testWidgets('hold no table that is gone', (tester) async {
      await pumpApp(tester, _tables(controller, tables));
      await select(tester, 0, 2, 3);
      expect(controller.range.of, isNotNull);
      expect(controller.cursor.of, controller.range.of);
      await pumpApp(tester, const SizedBox());
      expect(controller.range.ranges, const [MzCellRange(2, 'id', 3, 'id')]);
      expect(controller.range.of, isNull);
      expect(controller.cursor.of, isNull);
    });

    testWidgets('are cleared in the table the user is in', (tester) async {
      final cleared = <Object?>[];
      Future<void> pump() => pumpApp(
        tester,
        _tables(
          controller,
          tables,
          onClear: (table, clear) => cleared.addAll([
            for (final range in clear.ranges)
              for (var i = range.rows.$1; i <= range.rows.$2; i++)
                tables[table].elementAtOrNull(i),
          ]),
        ),
      );
      await pump();
      await select(tester, 0, 2, 2);
      await select(tester, 1, 2, 2);
      tables.last.insert(0, 'b9');
      await pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(cleared, ['b2']);
    });
  });

  group('rows that get other keys', () {
    late MzTableController controller;

    Future<_NamedState> pump(WidgetTester tester, _Named table) async {
      await tester.pumpWidget(table);
      return tester.state(find.byType(_Named));
    }

    setUp(() => controller = MzTableController());
    tearDown(() => controller.dispose());

    for (final tells in [true, false]) {
      testWidgets('keep their open editor, its text, its caret and the focus, '
          'told: $tells', (tester) async {
        final events = <MzCellEditEvent>[];
        final table = await pump(
          tester,
          _Named(controller: controller, onEdit: events.add),
        );
        await tapCell(tester, 1, 'x');
        await sendKey(tester, LogicalKeyboardKey.f2);
        await typeInEditor(tester, 'typed');
        controller.draft.text!.selection = const TextSelection.collapsed(
          offset: 2,
        );
        events.clear();
        table.give('b', ['a', 'c', 'd', 'b', 'e'], tells: tells);
        await tester.pump();
        await tester.pump();
        if (!tells) return expect(editorField, findsNothing);
        final editor = tester.widget<EditableText>(editorField);
        expect(editor.controller.text, 'typed');
        expect(editor.controller.selection.baseOffset, 2);
        expect(editor.focusNode.hasFocus, isTrue);
        expect(tester.getCenter(editorField).dy, closeTo(140, 1));
        expect(events, isEmpty);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        final end = events.whereType<MzCellEditEnd>().single;
        expect((end.rowKey, end.row, end.value), ('b', 3, 'typed'));
      });
    }

    testWidgets('keep the cursor and the ranges', (tester) async {
      final table = await pump(tester, _Named(controller: controller));
      await tapCell(tester, 1, 'y');
      controller.range.setRange(const MzCellRange(1, 'x', 2, 'y'));
      await tester.pump();
      table.give('b', ['b', 'c', 'a', 'd', 'e']);
      await tester.pump();
      expect(controller.cursor.value?.rowKey, 'b');
      expect(controller.range.range, const MzCellRange(0, 'x', 1, 'y'));
      await sendKey(tester, LogicalKeyboardKey.arrowDown);
      expect(controller.cursor.value?.rowKey, 'c');
    });

    testWidgets('stay in the drag', (tester) async {
      final events = <MzRowReorderEvent>[];
      final table = await pump(
        tester,
        _Named(controller: controller, onReorder: events.add),
      );
      final gesture = await tester.startGesture(const Offset(50, 60));
      await tester.pump(const Duration(milliseconds: 600));
      for (var i = 0; i < 5; i++) {
        await gesture.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect((events.first as MzRowReorderStart).rowKey, 'tmp');
      table.give('b', ['a', 'b', 'c', 'd', 'e']);
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await gesture.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      final end = events.last as MzRowReorderEnd;
      expect((end.rowKey, end.cancelled), ('b', false));
      expect(end.move?.keys, ['b']);
      expect(end.applyTo(table.rows), ['a', 'c', 'd', 'b', 'e']);
    });

    testWidgets('keep their open menu', (tester) async {
      final table = await pump(
        tester,
        _Named(
          controller: controller,
          menu: (context, details) => Text('menu of row ${details.index}'),
        ),
      );
      await tester.tapAt(const Offset(50, 60), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('menu of row 1'), findsOneWidget);
      table.give('b', ['a', 'c', 'b', 'd', 'e']);
      await tester.pumpAndSettle();
      expect(find.text('menu of row 2'), findsOneWidget);
    });

    testWidgets('stay where a range of ticked rows begins', (tester) async {
      MzRowSelectionChange? last;
      final table = await pump(
        tester,
        _Named(controller: controller, onRows: (change) => last = change),
      );
      await tapCell(tester, 1, 'x', kind: PointerDeviceKind.mouse);
      table.give('b', ['b', 'a', 'c', 'd', 'e']);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tapCell(tester, 2, 'x', kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(last?.selected, unorderedEquals(<Object>['b', 'a', 'c']));
    });

    testWidgets('stay in a drag of several rows, on screen or not', (
      tester,
    ) async {
      final events = <MzRowReorderEvent>[];
      final table = await pump(
        tester,
        _Named(
          controller: controller,
          rows: ['a', 'tmp', 'c', for (var i = 3; i < 60; i++) 'r$i'],
          onReorder: events.add,
          dragItems: (index) => [index - 1, index],
          indexed: true,
        ),
      );
      final gesture = await tester.startGesture(const Offset(50, 100));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(1200);
      await tester.pump();
      expect(find.text('x tmp'), findsNothing);
      table.give('b', ['new', 'a', 'b', ...table.rows.skip(2)]);
      await tester.pump();
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      final end = events.last as MzRowReorderEnd;
      expect((end.rowKey, end.cancelled), ('c', false));
      expect(end.move?.indexes, [2, 3]);
    });

    testWidgets('stay in a drag over cells that began on them', (tester) async {
      final table = await pump(
        tester,
        _Named(controller: controller, onFill: (_) {}),
      );
      final gesture = await tester.startGesture(
        const Offset(50, 60),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(const Offset(50, 100));
      await tester.pump();
      expect(controller.range.range, const MzCellRange(1, 'x', 2, 'x'));
      table.give('b', ['a', 'b', 'c', 'd', 'e']);
      await tester.pump();
      await gesture.moveTo(const Offset(150, 140));
      await tester.pump();
      await gesture.up();
      await tester.pump(kDoubleTapTimeout);
      expect(controller.range.range, const MzCellRange(1, 'x', 3, 'y'));
    });

    testWidgets('stay in a drag of their fill handle', (tester) async {
      final fills = <MzCellFill>[];
      final table = await pump(
        tester,
        _Named(controller: controller, onFill: fills.add),
      );
      await tapCell(tester, 1, 'x', kind: PointerDeviceKind.mouse);
      await tester.pump(kDoubleTapTimeout);
      final gesture = await tester.startGesture(
        const Offset(98, 78),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(const Offset(98, 100));
      await tester.pump();
      table.give('b', ['a', 'b', 'c', 'd', 'e']);
      await tester.pump();
      await gesture.moveTo(const Offset(98, 140));
      await tester.pump();
      await gesture.up();
      await tester.pump(kDoubleTapTimeout);
      expect(fills.single.sourceRows, [1]);
      expect(fills.single.targetRows, [2, 3]);
    });

    testWidgets('keep their swipe actions open', (tester) async {
      final deleted = <int>[];
      final table = await pump(
        tester,
        _Named(controller: controller, onDelete: deleted.add, indexed: true),
      );
      await tester.flingFrom(const Offset(180, 60), const Offset(-60, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Delete'), findsOneWidget);
      table.give('b', ['a', 'c', 'b', 'd', 'e']);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      expect(deleted, [2]);
      await tester.pumpAndSettle();
      expect(find.text('Delete'), findsNothing);
    });

    testWidgets('keep their widgets, whatever key another row has or had', (
      tester,
    ) async {
      for (final seed in fuzzSeeds(100)) {
        final random = math.Random(seed);
        final table = await pump(
          tester,
          _Named(
            key: ValueKey(seed),
            controller: controller,
            states: true,
            indexed: true,
          ),
        );
        Map<String, _RowState> states() {
          final all = tester.stateList<_RowState>(find.byType(_Row));
          final byRow = {for (final state in all) state.widget.row: state};
          expect(byRow, hasLength(all.length));
          return byRow;
        }

        final had = <String>{};
        for (var step = 0; step < 8; step++) {
          final before = states();
          final rows = [...table.rows];
          final names = <String, String>{};
          if (random.nextInt(4) > 0) {
            final row = rows[random.nextInt(rows.length)];
            // The key of a row that came with it already, or one of its own.
            final came = rows.where((name) => !had.contains(name)).toList();
            final name = came.isNotEmpty && random.nextInt(4) == 0
                ? came[random.nextInt(came.length)]
                : 'key $step';
            if (name != row) {
              rows.remove(name);
              rows[rows.indexOf(row)] = names[row] = name;
              had.addAll([row, name]);
            }
          }
          if (random.nextBool() && rows.length > 2) {
            had.add(rows.removeAt(random.nextInt(rows.length)));
          }
          if (random.nextBool() && rows.length < 12) {
            final free = [...had.where((name) => !rows.contains(name))];
            rows.insert(
              random.nextInt(rows.length),
              free.isNotEmpty && random.nextBool() ? free.last : 'new $step',
            );
          }
          if (random.nextInt(3) == 0) rows.shuffle(random);
          table.rename(names, rows);
          await tester.pump();
          final after = states();
          expect(after.keys, unorderedEquals(rows));
          for (final MapEntry(key: row, value: state) in after.entries) {
            final was = names.entries
                .where((name) => name.value == row)
                .firstOrNull
                ?.key;
            final kept = names.containsKey(row) ? null : before[row];
            expect(
              before.values.contains(state) ? state : null,
              was == null ? kept : before[was],
              reason: 'seed $seed, step $step: $row of $rows, by $names',
            );
          }
        }
      }
    });
  });
}

/// The tables on [controller], one over the other: each shows its rows, keyed
/// by themselves, in its [columns].
Widget _tables(
  MzTableController controller,
  List<List<String>> tables, {
  bool indexed = true,
  List<List<String>> columns = const [
    ['id', 'x', 'y'],
    ['id', 'x', 'y'],
  ],
  void Function(int table, MzCellClear clear)? onClear,
}) => Column(
  children: [
    for (final (table, rows) in tables.indexed)
      SizedBox(
        height: 280,
        child: MzTable.builder(
          key: ValueKey(rows.isEmpty ? table : rows.first[0]),
          controller: controller,
          rowCount: rows.length,
          rowKey: (i) => rows[i],
          indexOfRowKey: indexed
              ? (key) => switch (rows.indexOf(key as String)) {
                  -1 => null,
                  final i => i,
                }
              : null,
          itemExtent: 30,
          clipboard: onClear == null
              ? null
              : MzTableClipboard(onClear: (clear) => onClear(table, clear)),
          columns: [
            for (final id in columns[table])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(100),
                text: (i) => '$id ${rows[i]}',
              ),
          ],
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
        ),
      ),
  ],
);

/// Rows that the app names anew while the table shows them.
class _Named extends StatefulWidget {
  const _Named({
    required this.controller,
    super.key,
    this.rows = const ['a', 'tmp', 'c', 'd', 'e'],
    this.onEdit,
    this.onFill,
    this.onReorder,
    this.onRows,
    this.dragItems,
    this.onDelete,
    this.menu,
    this.states = false,
    this.indexed = false,
  });

  final MzTableController controller;
  final List<String> rows;
  final ValueChanged<MzCellEditEvent>? onEdit;
  final ValueChanged<MzCellFill>? onFill;
  final ValueChanged<MzRowReorderEvent>? onReorder;
  final ValueChanged<MzRowSelectionChange>? onRows;
  final List<int> Function(int index)? dragItems;
  final ValueChanged<int>? onDelete;
  final MzTableContextMenuBuilder? menu;

  /// Whether each row has a [_Row] in it.
  final bool states;

  /// Whether the table can look a row up by its key.
  final bool indexed;

  @override
  State<_Named> createState() => _NamedState();
}

class _NamedState extends State<_Named> {
  late List<String> rows = widget.rows;

  /// The row tmp is named [name] now, among [rows].
  void give(String name, List<String> rows, {bool tells = true}) =>
      rename({'tmp': name}, rows, tells: tells);

  /// The rows with [names] are named by their values now, among [rows].
  void rename(
    Map<String, String> names,
    List<String> rows, {
    bool tells = true,
  }) {
    setState(() => this.rows = rows);
    if (tells) widget.controller.rekeyRows((key) => names[key] ?? key);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: MzTable.builder(
        controller: widget.controller,
        rowCount: rows.length,
        rowKey: (i) => rows[i],
        indexOfRowKey: widget.indexed
            ? (key) => switch (rows.indexOf(key as String)) {
                -1 => null,
                final i => i,
              }
            : null,
        itemExtent: 40,
        header: null,
        columns: [
          for (final id in ['x', 'y'])
            MzColumn(
              id: id,
              width: const MzColumnWidth.fixed(100),
              text: (i) => '$id ${rows[i]}',
              editor: widget.onEdit == null ? null : textEditor,
              cellBuilder: widget.states && id == 'x'
                  ? (context, cell) => _Row(rows[cell.row])
                  : null,
            ),
        ],
        navigation: const MzTableNavigation.cells(),
        editing: switch ((widget.onEdit, widget.onFill)) {
          (null, null) => null,
          (final onEdit, final onFill) => MzTableEditing(
            onEdit: onEdit ?? (_) {},
            onFill: onFill,
          ),
        },
        rowSwiping: switch (widget.onDelete) {
          final onDelete? => MzRowSwiping(
            end: [MzSwipeAction(label: 'Delete', onPressed: onDelete)],
          ),
          null => null,
        },
        rowReordering: switch (widget.onReorder) {
          final onReorder? => MzRowReordering(
            onReorder: onReorder,
            dragItems: widget.dragItems,
          ),
          null => null,
        },
        selection: switch (widget.onRows) {
          final onRows? => MzTableSelection.rows(
            selected: MzSelectedRows.none,
            onChanged: onRows,
          ),
          null when widget.onFill != null => const MzTableSelection.cells(),
          null => null,
        },
        contextMenuBuilder: widget.menu,
      ),
    ),
  );
}

/// A widget with a State in the row keyed [row].
class _Row extends StatefulWidget {
  const _Row(this.row);

  final String row;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  @override
  Widget build(BuildContext context) => Text(widget.row);
}

class _Client implements MzTableViewClient {
  final reveals = <(int, Object)>[];

  @override
  BuildContext get context => throw UnimplementedError();

  @override
  MzColumnPlan? activeColumnPlan;

  @override
  List<Object>? get columnOrder => null;

  @override
  Iterable<(int, List<Object>)> selectedCells(MzTableDelegate? rows) =>
      const [];

  @override
  void rekeyRows(Object? Function(Object? key) newKeyOf) {}

  @override
  ({int first, int last})? get rowsInView => null;

  @override
  int? get rowAtTop => null;

  @override
  MzTableDelegate get delegate => throw UnimplementedError();

  @override
  Rect? cellRect(int row, Object column, {bool clipped = true}) => null;

  @override
  ScrollPosition get horizontalPosition => throw UnimplementedError();

  /// What the open editor refuses, or null.
  String? refuses;
  int commits = 0;

  @override
  MzColumnMenuDetails? columnMenuOf(Object id, Offset position) => null;

  @override
  String? commitOpenEdit() {
    commits++;
    return refuses;
  }

  @override
  void revealHeaderCell(Object columnId) {}

  @override
  bool get hasActiveDrag => false;

  @override
  bool cancelActiveDrag() => false;

  @override
  Future<void> revealCell(
    int row,
    Object columnId, {
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
    double? alignment,
  }) async => reveals.add((row, columnId));
}

// --- Helpers from mz_table_controller_default_test.dart ---
/// A table of columns a, b, c under an [MzDefaultTableController] of
/// [given], with [controller] its own (the app's) when set.
Widget _app({
  required MzTableController? given,
  MzTableController? controller,
  bool hideB = false,
  Key? key,
}) => MaterialApp(
  home: Material(
    child: MzDefaultTableController(
      controller: given,
      columnId: 'a',
      child: SizedBox(
        width: 500,
        height: 300,
        child: MzTable.builder(
          key: key,
          controller: controller,
          rowCount: 3,
          rowKey: (i) => i,
          itemExtent: editRowHeight,
          selection: const MzTableSelection.cells(),
          editing: MzTableEditing(onEdit: (_) {}),
          columns: [
            for (final id in ['a', 'b', 'c'])
              MzColumn(
                id: id,
                title: id.toUpperCase(),
                width: const MzColumnWidth.fixed(editColumnWidth),
                hidden: id == 'b' && hideB,
                text: (row) => '$id$row',
                editor: textEditor,
              ),
          ],
        ),
      ),
    ),
  ),
);

/// The controller the table shows, as a widget inside it reads it.
MzTableController? _shown(WidgetTester tester) =>
    MzSliverTable.maybeControllerOf(
      tester.element(
        find
            .descendant(
              of: find.byType(MzSliverTable),
              matching: find.byWidgetPredicate((_) => true),
            )
            .first,
      ),
    );

Future<void> _type(WidgetTester tester) async {
  await tapCell(tester, 1, 'b');
  await sendKey(tester, LogicalKeyboardKey.f2);
  expect(editorField, findsOneWidget, reason: 'the editor opened');
  await typeInEditor(tester, 'half');
}

// --- Helpers from mz_table_controller_drafts_test.dart ---
class _Host extends StatefulWidget {
  const _Host({required this.controller, this.filters = false, super.key});
  final MzTableController controller;
  final bool filters;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<String> columnIds = ['a', 'b', 'c'];
  List<int> ids = [for (var i = 0; i < 6; i++) i];

  void update(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 500,
          height: 400,
          child: MzTable.builder(
            rowCount: ids.length,
            rowKey: (i) => ids[i],
            // A new list is new data (audit 8 H-1: without it the rows
            // keep their keys through a swap of as many records).
            dataVersion: ids,
            itemExtent: 30,
            controller: widget.controller,
            columns: [
              for (final id in columnIds)
                MzColumn(
                  id: id,
                  title: id.toUpperCase(),
                  width: const MzColumnWidth.fixed(100),
                  filterKind: MzFilterInputKind.text,
                  text: (i) => '$id${ids[i]}',
                  editor: textEditor,
                ),
            ],
            filtering: widget.filters
                ? MzTableFiltering(onChanged: (_) {})
                : null,
            editing: MzTableEditing(onEdit: (_) {}),
          ),
        ),
      ),
    ),
  );
}

// --- Helpers from mz_table_controller_reveal_test.dart ---
final _columns = [
  MzColumn(
    id: 'value',
    width: const MzColumnWidth.fixed(150),
    text: (i) => 'row $i',
  ),
];

ScrollPosition _rows(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(MzTable),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

// --- Helpers from mz_table_controller_view_test.dart ---
const _rowHeight = 30.0;

List<MzColumn> _m5Columns(int count) => [
  for (var c = 0; c < count; c++)
    MzColumn(
      id: c,
      width: const MzColumnWidth.fixed(100),
      text: (row) => 'r$row c$c',
    ),
];
