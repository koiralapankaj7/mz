import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/counting_delegate.dart';
import '../support/edit_harness.dart';
import '../support/grouped_rows.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz table builder state', () {
    testWidgets('blend mode applies to the fill', (tester) async {
      await tester.pumpWidget(
        _table(
          const MzTableThemeData(
            rowDecoration: WidgetStatePropertyAll(
              MzRowDecoration(color: _fill, blendMode: BlendMode.multiply),
            ),
          ),
        ),
      );
      expect(
        renderRow(tester, dataRow(0)),
        paints..something((method, arguments) {
          if (method != #drawRect) return false;
          final paint = arguments[1]! as Paint;
          return paint.color.toARGB32() == _fill.toARGB32() &&
              paint.blendMode == BlendMode.multiply;
        }),
      );
    });

    testWidgets('skipFirst draws row lines between rows only', (tester) async {
      await tester.pumpWidget(
        _table(
          const MzTableThemeData(
            border: MzTableBorder(row: _line, skipFirst: true),
          ),
        ),
      );
      expect(_paintsLine(tester, 0, top: true), isFalse);
      expect(_paintsLine(tester, 0, top: false), isFalse);
      expect(_paintsLine(tester, 1, top: true), isTrue);
      await tester.pumpWidget(
        _table(const MzTableThemeData(border: MzTableBorder(row: _line))),
      );
      expect(_paintsLine(tester, 0, top: false), isTrue);
    });
  });

  group('mz table builder cost', () {
    // The delegate reads one event may make: about 4 per shown row.
    final budget = visibleRows * 8;

    testWidgets('the mount reads O(visible) rows', (tester) async {
      final calls = DelegateCalls();
      await pumpBigTable(
        tester,
        MzTable(delegate: CountingDelegate(bigRows, calls), columns: _cols),
      );
      await unmount(tester);
      expect(calls.rowKindAt, lessThan(budget), reason: '$calls');
      expect(calls.total, lessThan(budget * 2), reason: '$calls');
    });

    testWidgets('one row appended without a data version reads O(visible) '
        'rows', (tester) async {
      final calls = DelegateCalls();
      var rows = bigRows;
      final cols = _colsOf(() => rows);
      await pumpBigTable(
        tester,
        Host(
          builder: (context, host) =>
              MzTable(delegate: CountingDelegate(rows, calls), columns: cols),
        ),
      );
      final host = tester.state<HostState>(find.byType(Host));
      final more = [...bigRows, PRow(rowCountBig)];
      calls.reset();
      await measureFrame(
        tester,
        () async => host.update(() => rows = more),
        rows: tableRows,
      );
      // The appended row shows at the end.
      final v = scrollOf(tester, Axis.vertical);
      v.jumpTo(v.maxScrollExtent);
      await tester.pump();
      expect(
        tester
            .widgetList<RawMzTableRow>(find.byType(RawMzTableRow))
            .map((row) => row.rowKey),
        contains(rowCountBig),
      );
      await unmount(tester);
      expect(calls.total, lessThan(budget * 3), reason: '$calls');
    });

    // Contract A5: the rows on screen read their kind as the table's build
    // updates them; the append reads no other row's (no whole-list pass over
    // the 100,000 kinds).
    testWidgets('a delegate of data rows: an append reads only the kinds of '
        'the rows on screen', (tester) async {
      var reads = 0;
      var rows = bigRows;
      final cols = _colsOf(() => rows);
      await pumpBigTable(
        tester,
        Host(
          builder: (context, host) => MzTable(
            delegate: _CountingKinds(rows, () => reads++),
            columns: cols,
          ),
        ),
      );
      final host = tester.state<HostState>(find.byType(Host));
      reads = 0;
      await measureFrame(
        tester,
        () async => host.update(() => rows = [...bigRows, PRow(rowCountBig)]),
        rows: tableRows,
      );
      final mounted = mountedDataRows().length;
      await unmount(tester);
      expect(reads, lessThanOrEqualTo(mounted));
    });

    // A jump builds the shown rows and the cache area's in its frame (no
    // mount pacing by default), and lays each cell's text out once.
    testWidgets('a jump frame builds the shown and cached rows, each once', (
      tester,
    ) async {
      final calls = DelegateCalls();
      await pumpBigTable(
        tester,
        MzTable(delegate: CountingDelegate(bigRows, calls), columns: _cols),
      );
      final v = scrollOf(tester, Axis.vertical);
      calls.reset();
      late Probe p;
      final built = await listBuildsDuring(() async {
        p = await measureFrame(tester, () async {
          v.jumpTo(v.maxScrollExtent / 2);
        }, rows: tableRows);
      });
      await unmount(tester);
      // 31 shown rows and the 250 px cache area below them (about 9) and
      // above (about 9): 47 rows.
      expect(built, lessThanOrEqualTo(visibleRows + 16));
      expect(calls.total, lessThan(budget * 2), reason: '$calls');
      expect(p.text, lessThanOrEqualTo(built * 16));
    });

    testWidgets('a grouped table numbers its rows from its group index, once '
        'per row count', (tester) async {
      // A group row every 10 rows; the delegate knows each data row's place
      // among the data rows (as a data layer does), and counts the reads.
      var reads = 0;
      var kinds = 0;
      final delegate = MzTableBuilderDelegate(
        rowCount: rowCountBig,
        rowKey: (i) => i,
        indexOfRowKey: (key) => key as int,
        rowKindAt: (i) {
          kinds++;
          return i % 10 == 0
              ? const MzTableRowKind.group(level: 0)
              : MzTableRowKind.row;
        },
        groupRowOf: (i) => i % 10 == 0 ? null : i - i % 10,
        groupAt: (i) => i % 10 == 0
            ? MzTableGroup(
                key: i,
                columnId: 'c0',
                value: i,
                depth: 0,
                count: 9,
                collapsed: false,
              )
            : null,
        itemIndexOf: (i) {
          reads++;
          return i - i ~/ 10 - 1;
        },
      );
      await pumpBigTable(
        tester,
        MzTable(
          delegate: delegate,
          columns: [MzColumn.rowNumber(), ..._cols],
          grouping: const MzTableGrouping(),
        ),
      );
      // Data rows are numbered, group rows are not: rows 1 to 9, then 11.
      expect(columnTexts(tester, MzColumn.rowNumberId).take(10), [
        for (var n = 1; n <= 10; n++) '$n',
      ]);
      // The mount reads the places of the rows it shows, not of the rows
      // before them.
      expect(reads, lessThan(budget), reason: 'mount');
      final v = scrollOf(tester, Axis.vertical);
      reads = kinds = 0;
      final far = await measureFrame(
        tester,
        () async => v.jumpTo(30000),
        rows: tableRows,
      );
      expect(far.rowBuilds, lessThanOrEqualTo(visibleRows * 2));
      expect(reads, lessThan(budget), reason: 'far');
      expect(kinds, lessThan(budget * 2), reason: 'far kinds');
      await measureFrame(tester, () async => v.jumpTo(0), rows: tableRows);
      reads = 0;
      final back = await measureFrame(
        tester,
        () async => v.jumpTo(30000),
        rows: tableRows,
      );
      await unmount(tester);
      expect(back.rowBuilds, lessThanOrEqualTo(visibleRows * 2));
      expect(reads, lessThan(budget), reason: 'back');
    });
  });

  group('mz table builder in place', () {
    for (final columnsInField in [true, false]) {
      for (final keyed in [true, false]) {
        testWidgets('builder, a new sorted list, same count, no dataVersion '
            '(columns in a field: $columnsInField, keyed: $keyed): the cells '
            'show the new order', (tester) async {
          await tester.pumpWidget(
            _Host(columnsInField: columnsInField, keyed: keyed),
          );
          expect(columnTexts(tester, 'name'), ['c', 'a', 'b']);
          final host = tester.state<_HostState>(find.byType(_Host));
          // ignore: invalid_use_of_protected_member
          host.setState(() => host.names = [...host.names]..sort());
          await tester.pump();
          expect(columnTexts(tester, 'name'), ['a', 'b', 'c']);
        });
      }
    }

    testWidgets('builder, data changed in place: only the changed cell lays '
        'out again', (tester) async {
      await tester.pumpWidget(const _Host(columnsInField: true, keyed: false));
      final host = tester.state<_HostState>(find.byType(_Host));
      // ignore: invalid_use_of_protected_member
      host.setState(() => host.names[1] = 'z');
      await tester.pump();
      expect(columnTexts(tester, 'name'), ['c', 'z', 'b']);
    });

    testWidgets('builder, widget cells in a field: they build again with the '
        "app's data", (tester) async {
      await tester.pumpWidget(
        const _Host(columnsInField: true, keyed: false, widgetCells: true),
      );
      expect(find.text('cell c'), findsOneWidget);
      final host = tester.state<_HostState>(find.byType(_Host));
      // ignore: invalid_use_of_protected_member
      host.setState(() => host.names = [...host.names]..sort());
      await tester.pump();
      expect(find.text('cell c'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('cell a')).dy,
        lessThan(tester.getTopLeft(find.text('cell c')).dy),
      );
    });

    testWidgets("an app's own row takes its new widget on a parent rebuild, "
        'though its revision is the same', (tester) async {
      await tester.pumpWidget(const _CustomRowHost());
      expect(find.text('before'), findsOneWidget);
      final host = tester.state<_CustomRowHostState>(
        find.byType(_CustomRowHost),
      );
      // ignore: invalid_use_of_protected_member
      host.setState(() => host.banner = 'after');
      await tester.pump();
      expect(find.text('after'), findsOneWidget);
    });
  });

  group('mz table builder remount', () {
    testWidgets('opening a detail area keeps the row', (tester) async {
      Widget table(Set<Object> open) => MzTable.builder(
        rowCount: 5,
        rowKey: (i) => i,
        itemExtent: 30,
        rowDetails: MzRowDetails(
          builder: _detail,
          expanded: open,
          onExpansionChanged: _ignore,
        ),
        columns: _columns,
      );
      await pumpTable(tester, table(const {}));
      final before = _row(tester, 2);
      await pumpTable(tester, table(const {2}));
      expect(find.text('detail 2'), findsOneWidget);
      expect(identical(_row(tester, 2), before), isTrue, reason: 'remounted');
    });

    testWidgets('a tree row that gains children keeps the row', (tester) async {
      var parent = false;
      Widget table() => MzTable.builder(
        rowCount: 5,
        rowKey: (i) => i,
        treeAt: (i) => MzTreeNode(
          depth: 0,
          hasChildren: i == 2 && parent,
          expanded: false,
        ),
        itemExtent: 30,
        tree: const MzTableTree(onExpansionChanged: _ignore),
        columns: _columns,
      );
      await pumpTable(tester, table());
      final before = _row(tester, 2);
      parent = true;
      await pumpTable(tester, table());
      expect(identical(_row(tester, 2), before), isTrue, reason: 'remounted');
    });

    testWidgets('turning row taps on and off keeps a custom row', (
      tester,
    ) async {
      _Field.created = 0;
      Widget table({required bool on}) => MzTable(
        delegate: MzTableBuilderDelegate(
          rowCount: 3,
          rowKindAt: (i) => i == 1 ? MzTableRowKind.custom : MzTableRowKind.row,
          specialRowBuilder: (context, index, kind) => const _Field(),
        ),
        columns: _columns,
        gestures: on ? const MzTableGestures(onRowTap: _tap) : null,
      );
      await pumpTable(tester, table(on: false));
      await pumpTable(tester, table(on: true));
      await pumpTable(tester, table(on: false));
      expect(_Field.created, 1);
    });

    for (final setting in ['navigation', 'selection']) {
      testWidgets('turning $setting on and off keeps a group row', (
        tester,
      ) async {
        _Field.created = 0;
        final entries = <Object?>[tableGroup('g', count: 3), 1, 2, 3];
        Widget table({required bool on}) => MzTable(
          delegate: GroupedRows(entries, keyOf: (e) => e),
          columns: _columns,
          grouping: MzTableGrouping(
            groupRowBuilder: (context, index, group) => const _Field(),
          ),
          navigation: on && setting == 'navigation'
              ? const MzTableNavigation.rows()
              : null,
          selection: on && setting == 'selection'
              ? const MzTableSelection.rows(
                  selected: MzSelectedRows.none,
                  onChanged: _ignore,
                )
              : null,
        );
        await pumpTable(tester, table(on: false));
        await pumpTable(tester, table(on: true));
        await pumpTable(tester, table(on: false));
        expect(_Field.created, 1);
      });
    }
  });

  group('mz table builder reuse', () {
    late Map<String, int> builds;
    late List<MzColumnNode> columns;
    late List<_Item> items;

    MzTableDelegate data() {
      final shown = items;
      return MzTableBuilderDelegate(
        rowCount: shown.length,
        rowKey: (i) => shown[i].id,
        indexOfRowKey: (key) => shown.indexWhere((item) => item.id == key),
        dataVersion: shown,
      );
    }

    Future<void> pump(WidgetTester tester) => tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: SizedBox(
            width: 300,
            height: 300,
            child: MzTable(columns: columns, delegate: data()),
          ),
        ),
      ),
    );

    setUp(() {
      builds = {};
      items = [for (var i = 0; i < 5; i++) (id: 'r$i', label: 'row $i')];
      columns = [
        MzColumn(
          id: 'label',
          width: const MzColumnWidth.fixed(120),
          cellBuilder: (_, cell) {
            final item = items[cell.row];
            builds[item.id] = (builds[item.id] ?? 0) + 1;
            return Text(item.label);
          },
        ),
      ];
    });

    testWidgets('an item replaced in place shows in its row, each row built '
        'once', (tester) async {
      await pump(tester);
      builds.clear();
      items = [...items]..[3] = (id: 'r3', label: 'new');
      await pump(tester);
      expect(builds, {for (final item in items) item.id: 1});
      expect(find.text('new'), findsOneWidget);
      expect(find.text('row 3'), findsNothing);
    });

    testWidgets('moved rows show at their new place, each built once', (
      tester,
    ) async {
      await pump(tester);
      builds.clear();
      items = items.reversed.toList();
      await pump(tester);
      expect(builds, {for (final item in items) item.id: 1});
      final tops = [
        for (final item in items) tester.getTopLeft(find.text(item.label)).dy,
      ];
      expect(tops, [...tops]..sort());
    });
  });

  group('mz table builder unversioned changes', () {
    testWidgets('removing 45 rows near the top reads O(visible) row kinds', (
      tester,
    ) async {
      final calls = DelegateCalls();
      var entries = [...bigRows];
      await pumpBigTable(
        tester,
        Host(
          builder: (context, host) => MzTable(
            delegate: CountingDelegate(entries, calls),
            columns: _m5Cols,
          ),
        ),
      );
      final host = tester.state<HostState>(find.byType(Host));
      final fewer = [...entries]..removeRange(5, 50);
      calls.reset();
      await measureFrame(
        tester,
        () async => host.update(() => entries = fewer),
        rows: tableRows,
      );
      await unmount(tester);
      // Measured flat in the legacy table: 33.
      expect(calls.rowKindAt, lessThan(visibleRows * 3), reason: '$calls');
    });

    group('grouped', () {
      /// A group row every 100 rows.
      List<Object> grouped() => [
        for (var g = 0; g < 900; g++) ...[
          MzTableGroup(
            key: 'g$g',
            columnId: 'c0',
            value: 'g$g',
            depth: 0,
            count: 100,
            collapsed: false,
          ),
          ...bigRows.skip(g * 100).take(100),
        ],
      ];
      late DelegateCalls calls;

      Widget table(List<Object> entries) => MzTable(
        delegate: _Grouped(entries, calls),
        columns: _m5Cols,
        grouping: const MzTableGrouping(groupRowBuilder: _groupRow),
      );

      testWidgets('removing 45 rows near the top reads each row kind once', (
        tester,
      ) async {
        calls = DelegateCalls();
        var entries = grouped();
        await pumpBigTable(
          tester,
          Host(builder: (context, host) => table(entries)),
        );
        final host = tester.state<HostState>(find.byType(Host));
        final fewer = [...entries]..removeRange(5, 50);
        calls.reset();
        await measureFrame(
          tester,
          () async => host.update(() => entries = fewer),
          rows: tableRows,
        );
        await unmount(tester);
        // One pass over the new rows, the rows the table builds, and one build
        // per removed mounted row.
        expect(
          calls.rowKindAt,
          lessThan(fewer.length + visibleRows * 4),
          reason: '$calls',
        );
      });

      group('after a row count change', () {
        late ScrollPosition scroll;

        Future<void> pumpChanged(WidgetTester tester) async {
          calls = DelegateCalls();
          var entries = grouped();
          await pumpBigTable(
            tester,
            Host(builder: (context, host) => table(entries)),
          );
          tester
              .state<HostState>(find.byType(Host))
              .update(() => entries = [...entries]..removeRange(5, 50));
          await tester.pump();
          scroll = scrollOf(tester, Axis.vertical);
        }

        // Group g's row (after the change: group 0 holds 55 rows).
        double groupTop(int g) => (56 + (g - 1) * 101) * rowH;

        testWidgets('a jump reads the rows it shows and their group start', (
          tester,
        ) async {
          await pumpChanged(tester);
          calls.reset();
          // Row 60 of group 500.
          await measureFrame(tester, () async {
            scroll.jumpTo(groupTop(500) + 60 * rowH);
          }, rows: tableRows);
          final reads = calls.rowKindAt;
          // Group 500's row pins under the header.
          final pinned = tester.getTopLeft(find.text('g500')).dy;
          expect(find.text('g499'), findsNothing);
          await unmount(tester);
          expect(reads, lessThan(visibleRows * 8), reason: '$calls');
          expect(pinned, lessThan(3 * rowH));
        });

        testWidgets('a scroll reads the rows it brings', (tester) async {
          await pumpChanged(tester);
          scroll.jumpTo(groupTop(300));
          await tester.pump();
          final perStep = <int>[];
          for (var i = 0; i < 20; i++) {
            calls.reset();
            await measureFrame(tester, () async {
              scroll.jumpTo(scroll.pixels + 10 * rowH);
            }, rows: tableRows);
            perStep.add(calls.rowKindAt);
          }
          await unmount(tester);
          // Legacy: 20 per step of 10 rows (read, then built).
          expect(
            perStep,
            everyElement(lessThanOrEqualTo(20)),
            reason: '$perStep',
          );
        });
      });
    });
  });

  group('mz table lifecycle', () {
    late MzTableController controller;
    late List<String> names;
    setUp(() {
      controller = MzTableController();
      names = [for (var i = 0; i < 5; i++) 'n$i'];
    });
    tearDown(() => controller.dispose());

    Widget table() => MzTable.builder(
      rowCount: names.length,
      rowKey: (i) => i,
      controller: controller,
      navigation: const MzTableNavigation.cells(),
      columns: [
        MzColumn(
          id: 'name',
          width: const MzColumnWidth.fixed(120),
          text: (i) => names[i],
          editor: textEditor,
        ),
      ],
      editing: MzTableEditing(
        onEdit: onCommit((end) => names[end.row] = end.value! as String),
      ),
    );

    // The table moved to a new parent: a new element, the same controller.
    Widget moved({required bool padded}) => padded
        ? Padding(padding: const EdgeInsets.all(4), child: table())
        : table();

    Future<void> openWithDraft(WidgetTester tester) async {
      await pumpTable(tester, moved(padded: false));
      controller.cursor.value = const MzCellPosition(
        row: 1,
        rowKey: 1,
        column: 'name',
        active: true,
      );
      await tester.pumpAndSettle();
      await typeInEditor(tester, 'draft');
    }

    testWidgets('a table moved to a new parent keeps its controller', (
      tester,
    ) async {
      await pumpTable(tester, moved(padded: false));
      expect(controller.hasClients, isTrue);
      await pumpTable(tester, moved(padded: true));
      expect(tester.takeException(), isNull);
      expect(controller.hasClients, isTrue);
      unawaited(controller.revealCell(3, 'name'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a re-keyed table takes the controller over', (tester) async {
      await pumpTable(
        tester,
        KeyedSubtree(key: const ValueKey('a'), child: table()),
      );
      await pumpTable(
        tester,
        KeyedSubtree(key: const ValueKey('b'), child: table()),
      );
      expect(tester.takeException(), isNull);
      expect(controller.hasClients, isTrue);
      await pumpTable(tester, const SizedBox());
      expect(controller.hasClients, isFalse);
    });

    testWidgets('two tables showing one controller: a reveal scrolls each '
        '(ScrollController.animateTo), the one-table read throws', (
      tester,
    ) async {
      names = [for (var i = 0; i < 200; i++) 'n$i'];
      await pumpTable(
        tester,
        Column(
          children: [
            Expanded(child: table()),
            Expanded(child: table()),
          ],
        ),
      );
      expect(tester.takeException(), isNull);
      unawaited(controller.revealCell(150, 'name'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final scrolled = [
        for (final s in tester.stateList<ScrollableState>(
          find.byType(Scrollable),
        ))
          if (s.position.axis == Axis.vertical) s.position.pixels,
      ];
      expect(scrolled, hasLength(2));
      expect(scrolled, everyElement(greaterThan(0)));
      expect(() => controller.client, throwsStateError);
    });

    testWidgets('an open editor keeps its draft across the hand-over', (
      tester,
    ) async {
      await openWithDraft(tester);
      await pumpTable(tester, moved(padded: true));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(controller.cursor.value?.rowKey, 1);
      expect(controller.cursor.value?.active, isTrue);
      expect(editorText(tester), 'draft');
      expect(names[1], 'n1', reason: 'the draft is not committed');
    });

    testWidgets('an open editor keeps its draft across two hand-overs', (
      tester,
    ) async {
      await openWithDraft(tester);
      // The second editor takes the draft without typing; a third one
      // still gets it.
      await pumpTable(tester, moved(padded: true));
      await tester.pumpAndSettle();
      await pumpTable(tester, moved(padded: false));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(editorText(tester), 'draft');
      expect(names[1], 'n1', reason: 'the draft is not committed');

      // Committing ends the draft: the next editor of the cell shows the
      // written text, not the draft.
      await submitEditor(tester);
      await tester.pumpAndSettle();
      expect(names[1], 'draft');
      expect(controller.draft.value, isNull);
    });

    testWidgets(
      'a table makes one tooltip and one swipe state, never per row',
      (tester) async {
        // The notifiers the table makes, by type, while it builds, is hovered
        // and scrolls.
        final made = <String, int>{};
        void count(ObjectEvent event) {
          if (event is ObjectCreated && event.object is ChangeNotifier) {
            final type = event.object.runtimeType.toString();
            made[type] = (made[type] ?? 0) + 1;
          }
        }

        FlutterMemoryAllocations.instance.addListener(count);
        addTearDown(
          () => FlutterMemoryAllocations.instance.removeListener(count),
        );
        Future<void> use({required bool tooltips}) async {
          made.clear();
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 200,
              rowKey: (i) => i,
              columns: [
                MzColumn(
                  id: 'id',
                  width: const MzColumnWidth.fixed(80),
                  text: (i) => '$i',
                  tooltip: tooltips ? (i) => 'tip $i' : null,
                ),
              ],
            ),
          );
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: tester.getCenter(dataRow(1)));
          await mouse.moveBy(const Offset(0, 40));
          await tester.pump(const Duration(seconds: 2));
          await tester.drag(find.byType(MzTable), const Offset(0, -300));
          await tester.pumpAndSettle();
          await mouse.moveBy(const Offset(0, 40));
          await tester.pump(const Duration(seconds: 2));
          await mouse.removePointer();
          await tester.pumpWidget(const SizedBox());
        }

        // The table's own: the hover (the header's menu button's too, its row
        // -1), the drag preview, the tip, the open swipe row (a pointer, A7),
        // a key (the column a resize drags), with the controller's cursor;
        // 200 rows hovered and scrolled make none of their own.
        const own = {
          'ValueNotifier<MzTableVicinity?>': 1,
          'ValueNotifier<MzColumnPreview?>': 1,
          'ValueNotifier<MzCellTip?>': 1,
          'ValueNotifier<MzScreenPointer?>': 1,
          'ValueNotifier<Object?>': 1,
          'MzCellCursor': 1,
        };
        Map<String, int?> owned() => {
          for (final type in own.keys) type: made[type],
        };
        await use(tooltips: false);
        expect(owned(), own, reason: '$made');
        await use(tooltips: true);
        expect(owned(), own, reason: '$made');
      },
    );
  });
}

const _fill = Color(0xff00aa00);
const _line = BorderSide(color: Color(0xff111111));

Widget _table(MzTableThemeData style) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 300,
        child: MzTableTheme.merge(
          data: style.merge(const MzTableThemeData(dataRowHeight: 40)),
          child: MzTable.builder(
            rowCount: 3,
            rowKey: (i) => i,
            columns: [
              MzColumn(
                id: 'text',
                width: const MzColumnWidth.fixed(100),
                text: (i) => 'row $i',
              ),
            ],
          ),
        ),
      ),
    ),
  ),
);

/// Whether [row] paints a line of [_line]'s color at its top (or bottom).
bool _paintsLine(WidgetTester tester, int row, {required bool top}) {
  final render = renderRow(tester, dataRow(row));
  final y = top ? 0.0 : render.size.height - _line.width;
  var found = false;
  expect(
    render,
    paints..everything((method, args) {
      if (method == #drawRect &&
          (args[1]! as Paint).color.toARGB32() == _line.color.toARGB32() &&
          (args[0]! as Rect).top == y) {
        found = true;
      }
      return true;
    }),
  );
  return found;
}

// --- Helpers from mz_table_builder_cost_test.dart ---
final _cols = bigTableColumns();

/// [bigTableColumns] reading the list [rows] gives as it is now.
List<MzColumnNode> _colsOf(List<PRow> Function() rows) => [
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: const MzColumnWidth.fixed(120),
      text: (r) => rows()[r].at(c),
    ),
];

/// A builder delegate over `rows` (no row kinds, a row's revision its
/// item) that counts the kinds the table asks for.
class _CountingKinds extends MzTableBuilderDelegate {
  _CountingKinds(List<PRow> rows, this.onKind)
    : super(
        rowCount: rows.length,
        rowKey: (i) => rows[i].id,
        indexOfRowKey: (key) => key as int,
      );

  final void Function() onKind;

  @override
  MzTableRowKind rowKindAt(int index) {
    onKind();
    return super.rowKindAt(index);
  }
}

// --- Helpers from mz_table_builder_in_place_test.dart ---
class _Host extends StatefulWidget {
  const _Host({
    required this.columnsInField,
    required this.keyed,
    this.widgetCells = false,
  });

  final bool columnsInField;
  final bool keyed;
  final bool widgetCells;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<String> names = ['c', 'a', 'b'];

  late final List<MzColumnNode> _kept = _columns();

  List<MzColumnNode> _columns() => [
    MzColumn(
      id: 'name',
      title: 'Name',
      width: const MzColumnWidth.fixed(120),
      text: widget.widgetCells ? null : (i) => names[i],
      cellBuilder: widget.widgetCells
          ? (context, cell) => Text('cell ${names[cell.row]}')
          : null,
    ),
  ];

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: SizedBox(
        width: 300,
        height: 300,
        child: MzTable.builder(
          rowCount: names.length,
          rowKey: widget.keyed ? (i) => names[i] : null,
          itemExtent: 30,
          columns: widget.columnsInField ? _kept : _columns(),
        ),
      ),
    ),
  );
}

class _CustomRowHost extends StatefulWidget {
  const _CustomRowHost();

  @override
  State<_CustomRowHost> createState() => _CustomRowHostState();
}

class _CustomRowHostState extends State<_CustomRowHost> {
  String banner = 'before';

  late final List<MzColumnNode> columns = [
    MzColumn(
      id: 'a',
      title: 'A',
      width: const MzColumnWidth.fixed(120),
      text: (i) => 'a$i',
    ),
  ];

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: SizedBox(
        width: 300,
        height: 300,
        child: MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: 3,
            rowKindAt: (i) =>
                i == 1 ? MzTableRowKind.custom : MzTableRowKind.row,
            // A revision that leaves the banner out: the app's own row
            // still takes its new widget, as a ListView.builder child does.
            specialRowBuilder: (context, index, kind) => Text(banner),
          ),
          itemExtent: 30,
          columns: columns,
        ),
      ),
    ),
  );
}

// --- Helpers from mz_table_builder_remount_test.dart ---
final _columns = <MzColumnNode>[
  MzColumn(
    id: 'a',
    title: 'A',
    width: const MzColumnWidth.fixed(100),
    text: (i) => '$i',
  ),
];

Element _row(WidgetTester tester, int index) =>
    dataRow(index).evaluate().single;

Widget _detail(BuildContext context, int index) => Text('detail $index');

void _ignore(Object _) {}

MzGestureResult _tap(MzRowTapDetails _) => .forwarded;

class _Field extends StatefulWidget {
  const _Field();

  static int created = 0;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  @override
  void initState() {
    super.initState();
    _Field.created++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox(height: 30);
}

// --- Helpers from mz_table_builder_reuse_test.dart ---
typedef _Item = ({String id, String label});

// --- Helpers from mz_table_builder_unversioned_changes_test.dart ---
final _m5Cols = bigTableColumns();

Widget _groupRow(BuildContext context, int index, MzTableGroup group) =>
    SizedBox(height: rowH, child: Text('${group.value}'));

/// Grouped rows with no data version, counting their row kinds: the
/// table reads them as they show (a group row's place is the delegate's
/// own index of its group starts).
class _Grouped extends MzTableDelegate {
  _Grouped(this.entries, this.calls)
    : _starts = [
        for (var i = 0; i < entries.length; i++)
          if (entries[i] is MzTableGroup) i,
      ];

  final List<Object> entries;
  final DelegateCalls calls;
  final List<int> _starts;

  @override
  int get rowCount => entries.length;

  @override
  MzTableRowKind rowKindAt(int index) {
    calls.rowKindAt++;
    return switch (entries[index]) {
      final MzTableGroup g => MzTableRowKind.group(level: g.depth),
      _ => MzTableRowKind.row,
    };
  }

  @override
  Object? rowKey(int index) => switch (entries[index]) {
    final PRow row => row.id,
    final MzTableGroup g => g.key,
    _ => null,
  };

  @override
  MzTableGroup? groupAt(int index) => switch (entries[index]) {
    final MzTableGroup g => g,
    _ => null,
  };

  /// A data row's group row; a group row (one level) is in none.
  @override
  int? groupRowOf(int index) {
    if (entries[index] is MzTableGroup) return null;
    var lo = 0;
    var hi = _starts.length;
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      if (_starts[mid] <= index) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo == 0 ? null : _starts[lo - 1];
  }
}
