import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_table/extension.dart' show mzTableCursorRowOf;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/edit_harness.dart';
import '../support/grouped_rows.dart';
import '../support/perf_harness.dart';
import '../support/row_counters.dart';
import '../support/selection_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

void main() {
  group('mz sliver table', () {
    testWidgets('a header row, then the rows in order', (tester) async {
      await pumpApp(
        tester,
        _sliver(MzSliverTable.builder(rowCount: 100, columns: testColumns())),
      );
      final header = rowsOf(tester, role: MzTableRowRole.header).single;
      expect(header.debugCellTexts['name'], 'Name');
      expect(header.debugCellTexts['id'], 'Id');
      final names = columnTexts(tester, 'name');
      expect(names.take(3), ['Name 0', 'Name 1', 'Name 2']);
      expect(columnTexts(tester, 'id').take(2), ['1', '2']);
    });

    testWidgets('the header stays pinned as the rows scroll', (tester) async {
      final vertical = ScrollController();
      addTearDown(vertical.dispose);
      await pumpApp(
        tester,
        _sliver(
          MzSliverTable.builder(rowCount: 100, columns: testColumns()),
          vertical: vertical,
        ),
      );
      vertical.jumpTo(48.0 * 20);
      await tester.pump();
      final header = rowsOf(tester, role: MzTableRowRole.header).single;
      expect(header.localToGlobal(Offset.zero).dy, 0);
      expect(columnTexts(tester, 'name').first, isNot('Name 0'));
    });

    testWidgets('no header with header: null', (tester) async {
      await pumpApp(
        tester,
        _sliver(
          MzSliverTable.builder(
            rowCount: 5,
            columns: testColumns(),
            header: null,
          ),
        ),
      );
      expect(rowsOf(tester, role: MzTableRowRole.header), isEmpty);
      expect(columnTexts(tester, 'name').first, 'Name 0');
    });

    testWidgets('pinned rows sit in the header and footer slots', (
      tester,
    ) async {
      final vertical = ScrollController();
      addTearDown(vertical.dispose);
      await pumpApp(
        tester,
        _sliver(
          MzSliverTable.builder(
            rowCount: 200,
            columns: testColumns(),
            pinning: const MzTablePinning(
              leadingRowCount: 1,
              trailingRowCount: 1,
            ),
          ),
          vertical: vertical,
        ),
      );
      vertical.jumpTo(48.0 * 50);
      await tester.pump();
      RenderMzTableRow named(String name) => rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).singleWhere((row) => row.debugCellTexts['name'] == name);
      // Under the header row, and over the bottom edge.
      expect(named('Name 0').localToGlobal(Offset.zero).dy, 48);
      final last = named('Name 199');
      expect(last.localToGlobal(Offset.zero).dy + last.size.height, 600);
    });

    testWidgets('footer totals: the label in the first column', (tester) async {
      const columns = <MzColumnNode>[
        MzColumn(id: 'name', title: 'Name', text: nameOf),
        MzColumn(
          id: 'n',
          title: 'N',
          value: _number,
          aggregate: MzAggregate.sum,
        ),
      ];
      await pumpApp(
        tester,
        _sliver(
          MzSliverTable.builder(
            rowCount: 3,
            columns: columns,
            footer: const MzTableFooter.totals(totals: {'n': 3}),
          ),
        ),
      );
      final footer = rowsOf(tester, role: MzTableRowRole.footer).single;
      expect(footer.debugCellTexts, {'name': 'Total', 'n': '3'});
    });

    testWidgets('the empty view shows under the header', (tester) async {
      await pumpApp(
        tester,
        _sliver(
          MzSliverTable.builder(
            rowCount: 0,
            columns: testColumns(),
            emptyBuilder: (context) => const Text('No rows'),
          ),
        ),
      );
      expect(find.text('No rows'), findsOneWidget);
      expect(rowsOf(tester, role: MzTableRowRole.header), hasLength(1));
    });

    for (final hasScrollBody in [false, true]) {
      testWidgets('an empty view that does not fill the viewport leaves the '
          'slivers below in view (scrolls itself: $hasScrollBody)', (
        tester,
      ) async {
        Future<Rect> below({required bool fills}) async {
          await pumpApp(
            tester,
            CustomScrollView(
              slivers: [
                MzSliverTable.builder(
                  rowCount: 0,
                  columns: testColumns(),
                  emptyBuilder: (context) => const SizedBox(height: 50),
                  emptyHasScrollBody: hasScrollBody,
                  emptyFillsViewport: fills,
                  footer: MzTableFooter(
                    height: 30,
                    cellBuilder: (_, _) => const Text('foot'),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(key: ValueKey('b'))),
              ],
            ),
          );
          return tester.getRect(
            find.byKey(const ValueKey('b'), skipOffstage: false),
          );
        }

        final all = await below(fills: true);
        expect(
          all.top,
          greaterThanOrEqualTo(
            tester.getSize(find.byType(CustomScrollView)).height,
          ),
        );
        final own = await below(fills: false);
        final head = tester.getRect(
          find.byWidgetPredicate(
            (w) => w is RawMzTableRow && w.role == MzTableRowRole.header,
          ),
        );
        expect(own.top, head.bottom + 50 + 30);
      });
    }

    testWidgets('a Listenable delegate that notifies is read again', (
      tester,
    ) async {
      final rows = _LiveRows(['a', 'b']);
      addTearDown(rows.dispose);
      final columns = <MzColumnNode>[
        MzColumn(id: 'name', title: 'Name', text: (i) => rows.names[i]),
      ];
      await pumpApp(
        tester,
        _sliver(MzSliverTable(delegate: rows, columns: columns)),
      );
      expect(columnTexts(tester, 'name'), ['a', 'b']);
      rows
        ..names = ['c', 'd', 'e']
        ..notifyListeners();
      await tester.pump();
      expect(columnTexts(tester, 'name'), ['c', 'd', 'e']);
    });

    testWidgets('a new dataVersion reads the rows again', (tester) async {
      var names = ['a', 'b'];
      String nameAt(int i) => names[i];
      Widget table(Object version) => _sliver(
        MzSliverTable(
          delegate: MzTableBuilderDelegate(rowCount: 2, dataVersion: version),
          columns: [MzColumn(id: 'name', text: nameAt)],
        ),
      );
      await pumpApp(tester, table(1));
      expect(columnTexts(tester, 'name'), ['a', 'b']);
      names = ['x', 'y'];
      await pumpApp(tester, table(2));
      expect(columnTexts(tester, 'name'), ['x', 'y']);
    });

    testWidgets('the same inputs update no row (R12)', (tester) async {
      final columns = testColumns();
      const delegate = _SameRows();
      Widget table() =>
          _sliver(MzSliverTable(delegate: delegate, columns: columns));
      await pumpApp(tester, table());
      final before = rowsOf(tester).toSet();
      final counters = RowCounters(tableRows);
      await counters.record(() => pumpApp(tester, table()));
      expect(counters.layouts, 0);
      expect(counters.paintCount, 0);
      expect(rowsOf(tester).toSet(), before);
    });

    testWidgets('planOf gives descendants the plan', (tester) async {
      final columns = testColumns();
      MzColumnPlan? plan;
      await pumpApp(
        tester,
        _sliver(
          MzSliverTable(
            delegate: MzTableBuilderDelegate(
              rowCount: 1,
              rowKindAt: (_) => MzTableRowKind.custom,
              specialRowBuilder: (context, index, kind) {
                plan = MzSliverTable.planOf(context);
                return const SizedBox(height: 10);
              },
            ),
            columns: columns,
          ),
        ),
      );
      expect(plan?.allLeaves.map((c) => c.id), [
        for (final c in columns) (c as MzColumn).id,
      ]);
    });

    // Lead decision (after st2): without indexOfRowKey the table passes the
    // list no key lookup, as ListView.builder without a
    // findChildIndexCallback, so each row stays at its index.
    testWidgets('rowKey without indexOfRowKey: a rebuild keeps an open '
        'widget cell', (tester) async {
      final mounts = <int>[];
      Widget table() => _sliver(
        MzSliverTable.builder(
          rowCount: 5,
          rowKey: (i) => 'k$i',
          columns: [
            MzColumn(
              id: 'edit',
              width: const MzColumnWidth.fixed(200),
              cellBuilder: (_, cell) =>
                  _OpenCell(row: cell.row, mounts: mounts),
            ),
          ],
        ),
      );
      await pumpApp(tester, table());
      expect(mounts, [0, 1, 2, 3, 4]);
      await tester.enterText(find.byType(TextField).at(2), 'typed');
      await pumpApp(tester, table());
      await pumpApp(tester, table());
      expect(mounts, [0, 1, 2, 3, 4], reason: 'no cell mounted again');
      expect(find.text('typed'), findsOneWidget);
    });

    testWidgets('memory pressure clears the text cache', (tester) async {
      await pumpApp(
        tester,
        _sliver(MzSliverTable.builder(rowCount: 3, columns: testColumns())),
      );
      final row = rowsOf(tester, role: MzTableRowRole.data).first;
      expect(row.textCache.length, greaterThan(0));
      tester.binding.handleMemoryPressure();
      expect(row.textCache.length, 0);
    });
  });

  group('app builders', () {
    testWidgets('totals changed in place show after a rebuild', (tester) async {
      final totals = <Object, Object?>{'age': 10};
      List<MzColumnNode>? kept;
      late StateSetter set;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return MzTable(
                  delegate: MzTableBuilderDelegate(rowCount: people.length),
                  columns: kept ??= [
                    personColumn('name'),
                    MzColumn(
                      id: 'age',
                      title: 'Age',
                      width: const MzColumnWidth.fixed(100),
                      aggregate: MzAggregate.sum,
                      text: (i) => '${people[i].age}',
                    ),
                  ],
                  footer: MzTableFooter.totals(totals: totals),
                );
              },
            ),
          ),
        ),
      );
      final before = _footer(tester).debugCellTexts['age'];
      set(() => totals['age'] = 99);
      await tester.pump();
      final after = _footer(tester).debugCellTexts['age'];
      expect(before, contains('10'));
      expect(after, contains('99'), reason: 'footer still shows $after');
    });

    testWidgets('footer cellBuilder that reads app state rebuilds', (
      tester,
    ) async {
      var label = 'one';
      Widget? cell(BuildContext context, MzColumn column) =>
          column.id == 'name' ? Text('sum $label') : null;
      late StateSetter set;
      final cols = personColumns();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return MzTable(
                  delegate: MzTableBuilderDelegate(rowCount: people.length),
                  columns: cols,
                  footer: MzTableFooter(cellBuilder: cell),
                );
              },
            ),
          ),
        ),
      );
      expect(find.text('sum one'), findsOneWidget);
      set(() => label = 'two');
      await tester.pump();
      expect(find.text('sum two'), findsOneWidget);
    });

    testWidgets('header cellBuilder that reads app state rebuilds', (
      tester,
    ) async {
      var label = 'one';
      Widget? cell(BuildContext context, MzColumn column) =>
          column.id == 'name' ? Text('head $label') : null;
      late StateSetter set;
      final cols = personColumns();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return MzTable(
                  delegate: MzTableBuilderDelegate(rowCount: people.length),
                  columns: cols,
                  header: MzTableHeader(cellBuilder: cell),
                );
              },
            ),
          ),
        ),
      );
      expect(find.text('head one'), findsOneWidget);
      set(() => label = 'two');
      await tester.pump();
      expect(find.text('head two'), findsOneWidget);
    });

    testWidgets('row details builder that reads app state rebuilds', (
      tester,
    ) async {
      var label = 'one';
      Widget detail(BuildContext context, int index) => Text('detail $label');
      late StateSetter set;
      final cols = personColumns();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return MzTable(
                  delegate: MzTableBuilderDelegate(
                    rowCount: people.length,
                    rowKey: (i) => people[i].id,
                  ),
                  columns: cols,
                  rowDetails: MzRowDetails(
                    builder: detail,
                    expanded: {people[0].id},
                  ),
                );
              },
            ),
          ),
        ),
      );
      expect(find.text('detail one'), findsOneWidget);
      set(() => label = 'two');
      await tester.pump();
      expect(find.text('detail two'), findsOneWidget);
    });
  });

  group('columns in place', () {
    testWidgets("a column the app hides in place drops the table's own "
        'draft, as a new list does', (tester) async {
      await tester.pumpWidget(const _Host());
      final host = tester.state<_HostState>(find.byType(_Host));
      await tapCell(tester, 1, 'b');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await typeInEditor(tester, 'half');
      host.setHidden('b', hidden: true);
      await tester.pump();
      expect(editorField, findsNothing, reason: 'column b is hidden');
      host.setHidden('b', hidden: false);
      await tester.pump();
      await tester.pump();
      expect(editorField, findsNothing, reason: 'the draft went with b');
    });
  });

  group('forms', () {
    testWidgets('rows and header grow with a large text size (no extent)', (
      tester,
    ) async {
      Future<(double, double)> heights(double scale) async {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: MzTable.builder(
                  rowCount: people.length,
                  rowKey: (i) => people[i].id,
                  columns: personColumns(),
                ),
              ),
            ),
          ),
        );
        return (
          tester.getSize(dataRow(0)).height,
          tester.getSize(headerRow()).height,
        );
      }

      final (row, header) = await heights(1);
      expect(row, MzTableThemeData.defaultRowHeight);
      final (bigRow, bigHeader) = await heights(4);
      // One line of 14 px text at 400 % is 56 px: it fits in the rows.
      expect(bigRow, greaterThan(56 + 8));
      expect(bigHeader, greaterThan(header + 40));
    });

    group('row sources', () {
      testWidgets('builder: a header and the rows on screen', (tester) async {
        await _pump(
          tester,
          MzTable.builder(
            rowCount: 1000,
            columns: _tenColumns,
            itemExtent: _rowHeight,
          ),
        );
        expect(renderRow(tester, headerRow()).debugCellTexts[0], 'C0');
        final rows = _rows(tester);
        expect(rows.keys, containsAll([0, 1, 2, 5]));
        expect(rows[0]!.height, _rowHeight);
        // Under the header.
        expect(rows[0]!.top, _header(tester).bottom);
        expect(rows[1]!.top, rows[0]!.bottom);
      });

      testWidgets('list: one row per item, in order', (tester) async {
        await _pump(tester, _list(const [7, 3, 9]));
        final rows = _rows(tester);
        expect(rows.keys, [7, 3, 9]);
        expect(rows[3]!.top, rows[7]!.bottom);
        expect(renderRow(tester, dataRow(1)).debugCellTexts[0], 'r3 c0');
      });

      testWidgets('no header', (tester) async {
        await _pump(tester, _list(const [1, 2], header: null));
        expect(
          find.byWidgetPredicate(
            (w) => w is RawMzTableRow && w.role == MzTableRowRole.header,
          ),
          findsNothing,
        );
        expect(_rows(tester)[1]!.top, 0);
      });

      testWidgets('a moved row keeps its element by its key', (tester) async {
        await _pump(tester, _list(const [1, 2, 3]));
        Element of(int key) => find
            .byWidgetPredicate((w) => w is RawMzTableRow && w.rowKey == key)
            .evaluate()
            .single;
        final element = of(3);
        await _pump(tester, _list(const [3, 1, 2]));
        expect(of(3), same(element));
        expect(_rows(tester)[3]!.top, _rows(tester)[1]!.top - _rowHeight);
      });

      // Contract A5 (ruling A9-6 deleted rowRevision): a rebuild updates
      // each row on screen once, as `ListView.builder` builds its visible
      // children, and no row off screen.
      testWidgets('a rebuild updates the rows on screen, once each', (
        tester,
      ) async {
        Widget table() => MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: 50,
            rowKey: (i) => i,
            indexOfRowKey: (key) => key as int,
          ),
          columns: _tenColumns,
          itemExtent: _rowHeight,
        );
        await _pump(tester, table());
        final builds = await listBuildsDuring(() => _pump(tester, table()));
        expect(builds, lessThanOrEqualTo(mountedDataRows().length + 2));
      });
    });

    group('sliver form', () {
      testWidgets('under a SliverAppBar, header pinned under it', (
        tester,
      ) async {
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        await _pump(
          tester,
          CustomScrollView(
            controller: vertical,
            slivers: [
              const SliverAppBar(pinned: true, title: Text('Orders')),
              MzSliverTable.builder(
                rowCount: 200,
                rowKey: (i) => i,
                columns: _tenColumns,
                itemExtent: _rowHeight,
              ),
            ],
          ),
        );
        final bar = tester.getRect(find.byType(AppBar));
        expect(_title(tester, 0).top, greaterThanOrEqualTo(bar.bottom));
        vertical.jumpTo(1000);
        await tester.pump();
        final header = _title(tester, 0);
        expect(header.top, greaterThanOrEqualTo(bar.bottom));
        expect(header.top, lessThan(bar.bottom + 20));
        expect(
          _rows(tester).keys.cast<int>().reduce((a, b) => a < b ? a : b),
          greaterThan(20),
        );
      });

      testWidgets(
        'a sliver table gives its scrollbar a pinned strip on desktop',
        (tester) async {
          await _pump(
            tester,
            CustomScrollView(
              slivers: [
                MzSliverTable.builder(
                  rowCount: 200,
                  columns: _tenColumns,
                  itemExtent: _rowHeight,
                ),
              ],
            ),
          );
          final bar = find.byType(Scrollbar);
          expect(bar, findsWidgets);
          // At the bottom of the view, over no row.
          final strip = tester.getRect(bar.last);
          expect(strip.bottom, 400);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.linux),
      );
    });

    group('pinning', () {
      testWidgets('pinned row counts stay at the top and the bottom', (
        tester,
      ) async {
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        await _pump(
          tester,
          MzTable.builder(
            rowCount: 500,
            rowKey: (i) => i,
            columns: _tenColumns,
            itemExtent: _rowHeight,
            pinning: const MzTablePinning(
              leadingRowCount: 2,
              trailingRowCount: 1,
            ),
            verticalDetails: ScrollableDetails.vertical(controller: vertical),
          ),
        );
        vertical.jumpTo(3000);
        await tester.pump();
        final rows = _rows(tester);
        final header = _title(tester, 0);
        expect(rows[0]!.top, greaterThanOrEqualTo(header.bottom));
        expect(rows[1]!.top, rows[0]!.bottom);
        expect(rows[499]!.bottom, 400);
        expect(rows.keys, isNot(contains(2)));
      });

      testWidgets('pinned column counts stay while the body scrolls', (
        tester,
      ) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await _pump(
          tester,
          MzTable.builder(
            rowCount: 20,
            columns: _columns(leading: 1, trailing: 1),
            itemExtent: _rowHeight,
            horizontalDetails: ScrollableDetails.horizontal(
              controller: horizontal,
            ),
          ),
        );
        expect(_title(tester, 9).right, lessThanOrEqualTo(600));
        final first = _title(tester, 0).left;
        final body = _title(tester, 1).left;
        horizontal.jumpTo(150);
        await tester.pump();
        expect(_title(tester, 0).left, first);
        expect(_title(tester, 1).left, body - 150);
      });

      testWidgets('right to left: leading pins on the right', (tester) async {
        await _pump(
          tester,
          MzTable.builder(
            rowCount: 20,
            columns: _columns(leading: 1),
            itemExtent: _rowHeight,
          ),
          direction: TextDirection.rtl,
        );
        expect(_title(tester, 0).right, greaterThan(500));
        expect(_title(tester, 1).left, lessThan(_title(tester, 0).left));
      });
    });

    group('special and group rows', () {
      MzTableRowKind kindOf(int i) => i % 10 == 0
          ? const MzTableRowKind.group(level: 0)
          : MzTableRowKind.row;
      final starts = groupStartsOf(100, kindOf);

      /// Group rows every 10 rows: row 0 is a group, rows 1-9 its rows.
      final grouped = MzTableBuilderDelegate(
        rowCount: 100,
        rowKey: (i) => i,
        rowKindAt: kindOf,
        groupRowOf: (i) => starts[i] < 0 ? null : starts[i],
        groupAt: (i) => i % 10 == 0
            ? MzTableGroup(
                key: i,
                columnId: 0,
                value: i,
                depth: 0,
                count: 9,
                collapsed: false,
              )
            : null,
      );
      final grouping = MzTableGrouping(
        groupRowBuilder: (context, index, group) => ColoredBox(
          color: Colors.white,
          child: SizedBox(height: 24, child: Text('G$index')),
        ),
      );

      testWidgets('delegate: special rows by kind', (tester) async {
        await _pump(
          tester,
          MzTable(
            delegate: MzTableBuilderDelegate(
              rowCount: 4,
              rowKindAt: (i) => switch (i) {
                0 => const MzTableRowKind.group(level: 0),
                3 => MzTableRowKind.custom,
                _ => MzTableRowKind.row,
              },
              specialRowBuilder: (context, index, kind) => Text('$kind'),
            ),
            columns: _tenColumns,
            itemExtent: _rowHeight,
          ),
        );
        expect(find.text('MzTableRowKind.group(level: 0)'), findsOneWidget);
        expect(find.text('MzTableRowKind.custom'), findsOneWidget);
        expect(_rows(tester).keys, [1, 2]);
      });

      testWidgets('group rows stick under the header (sliver)', (tester) async {
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        await _pump(
          tester,
          CustomScrollView(
            controller: vertical,
            slivers: [
              const SliverAppBar(pinned: true, title: Text('Orders')),
              MzSliverTable(
                delegate: grouped,
                columns: _tenColumns,
                itemExtent: _rowHeight,
                grouping: grouping,
              ),
            ],
          ),
        );
        vertical.jumpTo(4 * 24 + 4 * 9 * _rowHeight + 100);
        await tester.pump();
        final header = renderRow(tester, headerRow());
        final headerRect = header.localToGlobal(Offset.zero) & header.size;
        expect(find.text('G40'), findsOneWidget);
        expect(tester.getRect(find.text('G40')).top, headerRect.bottom);
        expect(headerRect.top, greaterThanOrEqualTo(56));
      });

      testWidgets('group rows stick under the header (box)', (tester) async {
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        await _pump(
          tester,
          MzTable(
            delegate: grouped,
            columns: _tenColumns,
            itemExtent: _rowHeight,
            grouping: grouping,
            verticalDetails: ScrollableDetails.vertical(controller: vertical),
          ),
        );
        vertical.jumpTo(2 * 24 + 2 * 9 * _rowHeight + 100);
        await tester.pump();
        final header = renderRow(tester, headerRow());
        final headerRect = header.localToGlobal(Offset.zero) & header.size;
        expect(headerRect.top, 0);
        expect(tester.getRect(find.text('G20')).top, headerRect.bottom);
      });
    });
  });

  group('in scroll view revision', () {
    late MzTableController controller;
    late StateSetter setState;
    var selected = MzSelectedRows.none;
    setUp(() {
      controller = MzTableController();
      selected = MzSelectedRows.none;
    });
    tearDown(() => controller.dispose());

    Future<void> pump(WidgetTester tester) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: MzTableTheme(
              data: const MzTableThemeData(
                dataRowHeight: 40,
                rowDecoration: WidgetStateProperty.fromMap({
                  WidgetState.selected: MzRowDecoration(color: _selected),
                  WidgetState.focused: MzRowDecoration(color: _focused),
                }),
              ),
              child: StatefulBuilder(
                builder: (context, set) {
                  setState = set;
                  return CustomScrollView(
                    slivers: [
                      MzSliverTable(
                        controller: controller,
                        columns: [
                          MzColumn(
                            id: 'name',
                            width: const MzColumnWidth.fixed(150),
                            cellBuilder: (_, cell) => Text('row${cell.row}'),
                          ),
                        ],
                        delegate: MzTableBuilderDelegate(
                          rowCount: 20,
                          rowKey: (index) => index,
                          indexOfRowKey: (key) => key as int,
                        ),
                        navigation: const MzTableNavigation.rows(),
                        selection: MzTableSelection.rows(
                          selected: selected,
                          onChanged: (change) =>
                              set(() => selected = change.applyTo(selected)),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('a row selection shows', (tester) async {
      await pump(tester);
      expect(
        tester.renderObject(dataRow(1)),
        isNot(paints..rect(color: _selected)),
      );
      setState(() => selected = const MzSelectedRows({1}));
      await tester.pump();
      expect(tester.renderObject(dataRow(1)), paints..rect(color: _selected));
    });

    testWidgets('the keyboard row focus shows', (tester) async {
      await pump(tester);
      // A tap focuses the table and its row.
      await tester.tap(find.text('row0'));
      await tester.pump();
      controller.cursor.focusCell(2, null, rowKey: 2);
      await tester.pump();
      expect(tester.renderObject(dataRow(2)), paints..rect(color: _focused));
    });
  });

  group('in scroll view', () {
    testWidgets('a custom header replaces the default one', (tester) async {
      await tester.pumpWidget(
        _host(
          CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(
                child: SizedBox(height: 30, child: Text('custom header')),
              ),
              _table(header: null),
            ],
          ),
        ),
      );
      expect(find.text('custom header'), findsOneWidget);
      expect(find.text('ID'), findsNothing);
    });

    testWidgets('rows scroll horizontally with the header', (tester) async {
      final side = ScrollController();
      addTearDown(side.dispose);
      await tester.pumpWidget(_host(_body(_table(side: side))));
      final headerX = tester.getTopLeft(find.text('Col 1')).dx;
      final cellX = tester.getTopLeft(find.text('row0-1')).dx;
      side.jumpTo(100);
      await tester.pump();
      expect(tester.getTopLeft(find.text('Col 1')).dx, headerX - 100);
      expect(tester.getTopLeft(find.text('row0-1')).dx, cellX - 100);
    });

    testWidgets('a shrink-wrapping frame sizes to a shrink-wrapped body', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MzTableTheme(
                data: _style.copyWith(scrollbars: const MzTableScrollbars()),
                child: CustomScrollView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  slivers: [_table(count: 3)],
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      // Header plus three 40 px rows (and the scrollbar strip).
      expect(
        tester.getSize(find.byType(CustomScrollView)).height,
        lessThan(40 + 3 * 40 + 20),
      );
    });
  });

  group('looks', () {
    group('shared sideways offset', () {
      testWidgets('header and every row share one offset', (tester) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await _m6Pump(tester, _scrolling(horizontal));
        final header = _m6Title(tester, 3).left;
        horizontal.jumpTo(120);
        await tester.pump();
        expect(horizontal.offset, 120);
        expect(_m6Title(tester, 3).left, header - 120);
        final offsets = {
          for (final index in _m6Rows(tester).keys)
            renderRow(tester, dataRow(index)).horizontal.body,
        };
        expect(offsets, hasLength(1));
        expect(offsets.single.pixels, 120);
        // No row has a Scrollable of its own.
        expect(
          find.descendant(
            of: find.byType(RawMzTableRow),
            matching: find.byType(Scrollable),
          ),
          findsNothing,
        );
      });

      testWidgets('a drag on a row scrolls header and rows', (tester) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await _m6Pump(tester, _scrolling(horizontal));
        await tester.drag(dataRow(3), const Offset(-200, 0));
        await tester.pumpAndSettle();
        expect(horizontal.offset, greaterThan(100));
        expect(
          renderRow(tester, dataRow(5)).horizontal.body.pixels,
          horizontal.offset,
        );
      });

      testWidgets('horizontalDetails physics apply to the rows', (
        tester,
      ) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await _m6Pump(
          tester,
          _scrolling(horizontal, physics: const NeverScrollableScrollPhysics()),
        );
        await tester.drag(dataRow(3), const Offset(-200, 0));
        await tester.pumpAndSettle();
        expect(horizontal.offset, 0);
        // The app's controller still moves them.
        horizontal.jumpTo(50);
        await tester.pump();
        expect(renderRow(tester, dataRow(3)).horizontal.body.pixels, 50);
      });

      testWidgets('after a sideways scroll, text and hit tests follow it', (
        tester,
      ) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await _m6Pump(
          tester,
          MzTable.builder(
            rowCount: 100,
            columns: _m6Columns(10, 1),
            itemExtent: _m6RowHeight,
            horizontalDetails: ScrollableDetails.horizontal(
              controller: horizontal,
            ),
          ),
        );
        final row = renderRow(tester, dataRow(2));
        final text = textRect(tester, dataRow(2), 3)!.left;
        for (final x in [1.0, 10.0, 40.0, 50.0]) {
          horizontal.jumpTo(x);
          await tester.pump();
        }
        expect(textRect(tester, dataRow(2), 3)!.left, text - 50);
        final rowRect = tester.getRect(dataRow(2));
        final result = BoxHitTestResult();
        row.hitTest(result, position: Offset(rowRect.width - 5, 5));
        expect(result.path, isNotEmpty);
      });
    });

    group('row extents and looks', () {
      testWidgets('itemExtentBuilder sizes each row', (tester) async {
        await _m6Pump(
          tester,
          MzTable.builder(
            rowCount: 10,
            columns: _m6TenColumns,
            itemExtentBuilder: (i) => 20.0 + i * 5,
          ),
        );
        final rows = _m6Rows(tester);
        expect(rows[0]!.height, 20);
        expect(rows[3]!.height, 35);
        expect(rows[4]!.top, rows[3]!.bottom);
      });

      testWidgets('without an extent, rows size to their content', (
        tester,
      ) async {
        await _m6Pump(
          tester,
          MzTable.builder(
            rowCount: 4,
            columns: [
              ..._m6Columns(2),
              MzColumn(
                id: 'tall',
                title: 'Tall',
                width: const MzColumnWidth.fixed(_m6ColumnWidth),
                cellBuilder: (context, cell) =>
                    SizedBox(height: cell.row == 2 ? 90 : 10),
              ),
            ],
          ),
        );
        final rows = _m6Rows(tester);
        expect(rows[2]!.height, 90);
        // At least the theme's row height.
        expect(rows[1]!.height, MzTableThemeData.defaultRowHeight);
      });

      testWidgets('a row style: decoration and padding', (tester) async {
        const stripe = MzRowDecoration(color: Color(0xFF123456));
        await _m6Pump(
          tester,
          MzTable.builder(
            rowCount: 10,
            columns: _m6TenColumns,
            itemExtent: _m6RowHeight,
            style: MzTableStyle(
              row: (i) => i == 1
                  ? const MzRowStyle(
                      decoration: WidgetStatePropertyAll(stripe),
                      padding: EdgeInsets.symmetric(vertical: 5),
                    )
                  : null,
            ),
          ),
        );
        // The row paints its style's decoration (a data row's own, read in
        // paint; the legacy row held it).
        expect(
          renderRow(tester, dataRow(1)),
          paints..something(
            (method, args) =>
                method == #drawRect &&
                (args[1]! as Paint).color.toARGB32() ==
                    stripe.color!.toARGB32(),
          ),
        );
        final rows = _m6Rows(tester);
        // Inside the row's extent.
        expect(rows[1]!.height, _m6RowHeight - 10);
        expect(rows[1]!.top - rows[0]!.bottom, 5);
      });
    });
  });

  group('navigation default', () {
    late MzTableController controller;
    late AppRows selected;
    setUp(() {
      controller = MzTableController();
      selected = AppRows();
    });
    tearDown(() {
      controller.dispose();
      selected.dispose();
    });

    Future<void> pump(
      WidgetTester tester, {
      required bool sliver,
      MzTableNavigation? navigation,
    }) => pumpTable(
      tester,
      AppRowsBuilder(
        rows: selected,
        builder: (context, rows) {
          final selection = MzTableSelection.rows(
            selected: rows,
            onChanged: (change) => selected.take(change.applyTo(rows)),
          );
          return sliver
              ? CustomScrollView(
                  slivers: [
                    MzSliverTable(
                      delegate: MzTableBuilderDelegate(
                        rowCount: 5,
                        rowKey: (i) => i,
                        indexOfRowKey: (key) => key as int,
                      ),
                      columns: _m7Columns,
                      controller: controller,
                      selection: selection,
                      navigation: navigation,
                    ),
                  ],
                )
              : MzTable.builder(
                  rowCount: 5,
                  rowKey: (i) => i,
                  indexOfRowKey: (key) => key as int,
                  columns: _m7Columns,
                  controller: controller,
                  selection: selection,
                  navigation: navigation,
                );
        },
      ),
    );

    for (final sliver in [false, true]) {
      final form = sliver ? 'MzSliverTable' : 'MzTable';
      testWidgets('$form: without navigation a table that selects takes the '
          'keys of a cell grid', (tester) async {
        await pump(tester, sliver: sliver);
        await _key(tester, LogicalKeyboardKey.tab);
        expect(
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<MzSliverTable>(),
          isNotNull,
          reason: 'one Tab stop',
        );
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(controller.cursor.value?.row, 0);
        await _key(tester, LogicalKeyboardKey.space);
        expect(selected.rows, {0});
        await _key(tester, LogicalKeyboardKey.arrowDown);
        await _key(tester, LogicalKeyboardKey.space);
        expect(selected.rows, contains(1));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await _key(tester, LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect(selected.value, const MzSelectedRows({0, 1, 2, 3, 4}));
        expect(shownSelected(tester), {
          0,
          1,
          2,
          3,
          4,
        }, reason: 'Ctrl+A: every row');
      });

      testWidgets('$form: without navigation a cell selection extends a '
          'range from the keyboard', (tester) async {
        final columns = [
          for (final id in ['a', 'b'])
            MzColumn(
              id: id,
              width: const MzColumnWidth.fixed(100),
              text: (i) => '$id$i',
            ),
        ];
        const delegate = MzTableBuilderDelegate(rowCount: 5);
        const selection = MzTableSelection.cells();
        await pumpTable(
          tester,
          sliver
              ? CustomScrollView(
                  slivers: [
                    MzSliverTable(
                      delegate: delegate,
                      columns: columns,
                      controller: controller,
                      selection: selection,
                    ),
                  ],
                )
              : MzTable(
                  delegate: delegate,
                  columns: columns,
                  controller: controller,
                  selection: selection,
                ),
        );
        await _key(tester, LogicalKeyboardKey.tab);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(controller.cursor.value, isNotNull);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await _key(tester, LogicalKeyboardKey.arrowRight);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        final range = controller.range.ranges.single;
        expect(range.anchorColumn, isNot(range.focusColumn));
        expect(range.anchorRow, isNot(range.focusRow));
      });
    }

    testWidgets('a table that neither selects nor edits takes no keys', (
      tester,
    ) async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 5,
          columns: _m7Columns,
          controller: controller,
        ),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<MzTable>(),
        isNull,
      );
      expect(controller.cursor.value, isNull);
    });

    testWidgets('an editable table takes the keys; with focusMode none a '
        'press edits at once', (tester) async {
      Future<void> pumpEditable(MzTableNavigation? navigation) => pumpTable(
        tester,
        MzTable.builder(
          rowCount: 5,
          rowKey: (i) => i,
          controller: controller,
          navigation: navigation,
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(120),
              text: (i) => 'a$i',
              editor: (context, cell, draft) =>
                  MzCellTextEditor(cell: cell, draft: draft),
            ),
          ],
          editing: MzTableEditing(onEdit: (_) {}),
        ),
      );
      await pumpEditable(null);
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(controller.cursor.value?.row, 0);
      expect(find.byType(EditableText), findsNothing);
      // A first press puts the cursor there; one on the cursor edits.
      await tester.tapAt(cellRect(tester, dataRow(2), 'a')!.center);
      await tester.pump(kDoubleTapTimeout);
      expect(controller.cursor.value?.row, 2);
      expect(find.byType(EditableText), findsNothing);
      await tester.tapAt(cellRect(tester, dataRow(2), 'a')!.center);
      await tester.pump(kDoubleTapTimeout);
      expect(find.byType(EditableText), findsOneWidget);

      // Keys off: a press edits at once, as a form's field does.
      await tester.pumpWidget(const SizedBox());
      controller.cursor.value = null;
      await pumpEditable(
        const MzTableNavigation.cells(focusMode: MzCellFocusMode.none),
      );
      await tester.tapAt(cellRect(tester, dataRow(3), 'a')!.center);
      await tester.pump(kDoubleTapTimeout);
      expect(find.byType(EditableText), findsOneWidget);
    });

    testWidgets('a table that selects with the pointer only takes no keys', (
      tester,
    ) async {
      await pump(
        tester,
        sliver: false,
        navigation: const MzTableNavigation.cells(
          focusMode: MzCellFocusMode.none,
        ),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.space);
      expect(selected.rows, isEmpty);
      expect(controller.cursor.value, isNull);
      await tester.tapAt(cellRect(tester, dataRow(1), 'a')!.center);
      await tester.pump();
      expect(selected.rows, {1});
    });
  });

  group('row builds', () {
    late HostState host;

    /// Pumps a table that [table] builds from the host's state.
    Future<void> pump(WidgetTester tester, Widget Function() table) =>
        pumpTable(
          tester,
          Host(
            builder: (context, state) {
              host = state;
              return table();
            },
          ),
        );

    // Audit 7 (P7-3, contract: "a new row-style closure each build: no
    // cache is invalidated by closure identity"): the rows compare the looks
    // a new row style gives them with the ones they laid out with. Equal
    // looks build no cell; another look restyles the rows, and a widget
    // cell takes its new text style from its row's layout (its
    // DefaultTextStyle) without building again.
    testWidgets('a new row look restyles the rows', (tester) async {
      final builds = _Builds(() => people);
      Color? color;
      var given = false;
      await pump(
        tester,
        () => MzTable(
          delegate: _m8List(people),
          columns: builds.columns,
          itemExtent: 30,
          style: MzTableStyle(
            row: given
                ? (_) => color == null
                      ? null
                      : MzRowStyle(
                          textStyle: WidgetStatePropertyAll(
                            TextStyle(color: color),
                          ),
                        )
                : null,
          ),
        ),
      );
      expect(builds.take(), {1, 2, 3, 4, 5});
      // A row style that gives no look: each row on screen builds once.
      host.update(() => given = true);
      await tester.pump();
      expect(builds.take(), {1, 2, 3, 4, 5});
      Color? shown() =>
          DefaultTextStyle.of(tester.element(find.text('built Bob')))
              .style
              .color;
      final before = shown();
      // One that gives another text color: the rows show it.
      host.update(() => color = const Color(0xff00ff00));
      await tester.pump();
      expect(shown(), const Color(0xff00ff00));
      expect(before, isNot(const Color(0xff00ff00)));
    });

    testWidgets('a move builds each row on screen once, at its place', (
      tester,
    ) async {
      var order = [...people];
      final builds = _Builds(() => order);
      await pump(
        tester,
        () => MzTable(
          delegate: _m8List(order),
          columns: builds.columns,
          itemExtent: 30,
        ),
      );
      expect(builds.take(), {1, 2, 3, 4, 5});
      // Swap the first two: rows 3 to 5 keep their index.
      host.update(() => order = [people[1], people[0], ...people.skip(2)]);
      await tester.pump();
      expect(builds.take(), {1, 2, 3, 4, 5});
      expect(
        tester.getTopLeft(find.text('built ${people[1].name}')).dy,
        lessThan(tester.getTopLeft(find.text('built ${people[0].name}')).dy),
      );
    });

    testWidgets('a parent build of MzTable.builder with row keys reads only '
        'the shown rows', (tester) async {
      var reads = 0;
      await pump(
        tester,
        () => MzTable.builder(
          rowCount: 100000,
          rowKey: (i) {
            reads++;
            return i;
          },
          columns: [
            MzColumn(
              id: 'c0',
              title: 'C0',
              width: const MzColumnWidth.fixed(100),
              text: (r) => 'r$r',
            ),
          ],
        ),
      );
      reads = 0;
      host.update();
      await tester.pump();
      // Before: 100,042 (a key map of every row for the kept rows).
      expect(reads, lessThan(1000));
    });

    testWidgets('a parent build of MzTableBuilderDelegate builds each row on '
        'screen once and shows a replaced item', (tester) async {
      final people = [for (var i = 0; i < 10; i++) Person(i, 'p$i', 'c', i)];
      final builds = _Builds(() => people);
      await pump(
        tester,
        () => MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: people.length,
            rowKey: (i) => people[i].id,
            indexOfRowKey: (key) => key as int,
          ),
          columns: builds.columns,
        ),
      );
      expect(builds.take(), hasLength(10));
      host.update();
      await tester.pump();
      expect(builds.take(), hasLength(10));
      host.update(() => people[3] = const Person(3, 'new', 'c', 3));
      await tester.pump();
      expect(builds.take(), hasLength(10));
      expect(find.text('built new'), findsOneWidget);
    });

    // M4 of the conformance review: with a fit column, new rows make a new
    // plan (the fit widths are measured again), but the widget cells depend
    // on the columns, not on the plan: each row on screen builds once (A5),
    // not once more for the plan.
    testWidgets('with a fit column, a parent build builds each row once', (
      tester,
    ) async {
      final people = [for (var i = 0; i < 10; i++) Person(i, 'p$i', 'c', i)];
      final builds = _Builds(() => people);
      final columns = [
        ...builds.columns,
        MzColumn(
          id: 'fit',
          title: 'Fit',
          width: const MzColumnWidth.fit(),
          text: (i) => people[i].name,
        ),
      ];
      await pump(
        tester,
        () => MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: people.length,
            rowKey: (i) => people[i].id,
            indexOfRowKey: (key) => key as int,
          ),
          columns: columns,
        ),
      );
      expect(builds.take(), hasLength(10));
      host.update();
      await tester.pump();
      expect(builds.take(), hasLength(10));
      host.update(() => people[3] = const Person(3, 'a longer name', 'c', 3));
      await tester.pump();
      expect(builds.take(), hasLength(10));
      expect(find.text('built a longer name'), findsOneWidget);
    });

    testWidgets('a delegate changed in place shows its new rows on the next '
        'build', (tester) async {
      final live = _InPlaceRows();
      await pump(
        tester,
        () => MzTable(
          delegate: live,
          columns: [
            MzColumn(
              id: 'c0',
              title: 'C0',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'r${live.rows[i]}',
            ),
          ],
        ),
      );
      host.update(() {
        live
          ..rows = [1, 2, 3, 4, 5]
          ..version += 1;
      });
      await tester.pump();
      final shown = tester
          .widgetList<RawMzTableRow>(find.byType(RawMzTableRow))
          .map((row) => row.rowKey)
          .whereType<int>()
          .toList();
      expect(shown..sort(), [1, 2, 3, 4, 5]);
    });

    // Rewritten to the contract (R13, §2.3): the legacy table compared the
    // columns and rebuilt no row. Audit 7 (C7-8): the plan is kept by the
    // value of the columns list (its nodes); contract A5: the table's build
    // updates each row on screen once, its widget cells too.
    testWidgets('the same columns in a new list written in build build each '
        'row on screen once', (tester) async {
      final people = [for (var i = 0; i < 10; i++) Person(i, 'p$i', 'c', i)];
      final builds = _Builds(() => people);
      await pump(
        tester,
        () => MzTable(
          delegate: _m8List(people),
          // A new list of equal columns each build.
          columns: [...builds.columns],
        ),
      );
      expect(builds.take(), hasLength(people.length));
      final rows = await listBuildsDuring(() async {
        host.update();
        await tester.pump();
      });
      expect(rows, lessThanOrEqualTo(people.length + 2));
      expect(builds.take(), hasLength(people.length));
    });

    testWidgets('new column objects written in build build the widget cells '
        'once (R13)', (tester) async {
      final people = [for (var i = 0; i < 10; i++) Person(i, 'p$i', 'c', i)];
      final builds = _Builds(() => people);
      await pump(
        tester,
        () => MzTable(
          delegate: _m8List(people),
          // New column objects each build.
          columns: [
            for (final column in builds.columns)
              (column as MzColumn).copyWith(),
          ],
        ),
      );
      expect(builds.take(), hasLength(people.length));
      final rows = await listBuildsDuring(() async {
        host.update();
        await tester.pump();
      });
      expect(rows, lessThanOrEqualTo(people.length + 2));
      expect(builds.take(), hasLength(people.length));
    });

    // Contract change: a row reads its staged values from the edit scope
    // by its identity (an InheritedModel aspect) and paints them. The app
    // rebuilds the table as it stages (its listener), so each widget cell
    // on screen builds once per build (contract A5), never more.
    testWidgets('staged and committed batch edits show in their rows', (
      tester,
    ) async {
      // The app stages the values and hands them back (blueprint 3).
      final app = EditApp(mode: MzEditMode.batch);
      addTearDown(app.dispose);
      final builds = _Builds(() => people);
      await pump(
        tester,
        () => app.listen(
          () => MzTable(
            delegate: _m8List(people),
            columns: builds.columns,
            itemExtent: 30,
            editing: MzTableEditing(
              mode: MzEditMode.batch,
              onEdit: app.onEdit,
              pending: app.pending,
            ),
          ),
        ),
      );
      builds.clear();
      final names = [for (final p in people) p.name];
      app
        ..stage(2, 'name', 'B')
        ..stage(4, 'name', 'D');
      await tester.pump();
      builds.take();
      expect(columnTexts(tester, 'name'), [
        names[0],
        'B',
        names[2],
        'D',
        names[4],
      ]);
      // Committed (the app writes nothing here): the rows show their data.
      expect(app.commitAll(), isTrue);
      await tester.pump();
      builds.take();
      expect(columnTexts(tester, 'name'), names);
      app.stage(5, 'name', 'E');
      await tester.pump();
      expect(columnTexts(tester, 'name').last, 'E');
      builds.take();
      app.discardAll();
      await tester.pump();
      builds.take();
      expect(columnTexts(tester, 'name'), names);
    });

    testWidgets('new filter inputs build each row on screen once', (
      tester,
    ) async {
      var inputs = const <Object, MzColumnFilterInput>{};
      final builds = _Builds(() => people);
      await pump(
        tester,
        () => MzTable(
          delegate: _m8List(people),
          columns: builds.columns,
          itemExtent: 30,
          filtering: MzTableFiltering(
            inputs: inputs,
            onChanged: (change) {
              final input = change.input;
              host.update(() => inputs = {input.columnId: input});
            },
          ),
        ),
      );
      builds.clear();
      host.update(
        () => inputs = const {
          'name': MzColumnFilterInput(columnId: 'name', text: 'a'),
        },
      );
      await tester.pump();
      expect(builds.take(), {1, 2, 3, 4, 5});
      expect(
        find.byWidgetPredicate(
          (w) => w is EditableText && w.controller.text == 'a',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a new editing closure on a parent build builds each row '
        'once', (tester) async {
      final builds = _Builds(() => people);
      await pump(
        tester,
        () => MzTable(
          delegate: _m8List(people),
          columns: builds.columns,
          itemExtent: 30,
          editing: MzTableEditing(onEdit: onCommit((edit) {})),
        ),
      );
      expect(builds.take(), hasLength(people.length));
      host.update();
      await tester.pump();
      expect(builds.take(), hasLength(people.length));
    });

    testWidgets('opening a detail area shows it under its row', (tester) async {
      final people = [for (var i = 0; i < 8; i++) Person(i, 'p$i', 'c', i)];
      final builds = _Builds(() => people);
      var expanded = <Object>{};
      // One builder for every build (compared by identity, as an
      // itemBuilder: a tear-off or a top-level function in an app).
      Widget detail(BuildContext context, int index) =>
          Text('detail ${people[index].name}');
      await pump(
        tester,
        () => MzTable(
          delegate: _m8List(people),
          columns: builds.columns,
          itemExtent: 30,
          rowDetails: MzRowDetails(builder: detail, expanded: expanded),
        ),
      );
      builds.clear();
      host.update(() => expanded = {2});
      await tester.pump();
      expect(find.text('detail p2'), findsOneWidget);
      expect(builds.take(), hasLength(people.length));
      host.update(() => expanded = {2, 5});
      await tester.pump();
      expect(find.text('detail p5'), findsOneWidget);
      expect(builds.take(), hasLength(people.length));
      host.update(() => expanded = {});
      await tester.pump();
      expect(find.textContaining('detail'), findsNothing);
      expect(builds.take(), hasLength(people.length));
    });

    testWidgets('new grouped columns build each row once', (tester) async {
      final people = [for (var i = 0; i < 8; i++) Person(i, 'p$i', 'c', i)];
      final builds = _Builds(() => people);
      var grouped = const <Object>[];
      await pump(
        tester,
        () => MzTable(
          delegate: _m8List(people),
          columns: builds.columns,
          itemExtent: 30,
          grouping: MzTableGrouping(groupedColumns: grouped),
        ),
      );
      builds.clear();
      host.update(() => grouped = const ['name']);
      await tester.pump();
      expect(builds.take(), hasLength(people.length));
    });
  });

  group('row looks', () {
    testWidgets("a row style resolves with each row's states", (tester) async {
      final seen = <int, Set<WidgetStatesConstraint>>{};
      await pumpApp(
        tester,
        _m9Table(
          selected: const {1},
          row: (index) => MzRowStyle(
            enabled: index != 2,
            highlighted: index == 3,
            textStyle: WidgetStateProperty.resolveWith((states) {
              final all = states as MzTableStates;
              seen[index] = {...all, ...all.tableStates};
              return null;
            }),
          ),
        ),
      );
      expect(seen[0], isEmpty);
      expect(seen[1], {WidgetState.selected});
      expect(seen[2], {WidgetState.disabled});
      expect(seen[3], {MzTableState.highlighted});
    });

    testWidgets("a row style's decoration and overlay paint by state, the "
        "theme's layers under the states it leaves null", (tester) async {
      await pumpApp(
        tester,
        _m9Table(
          selected: const {1},
          row: (index) => switch (index) {
            0 => const MzRowStyle(
              decoration: WidgetStateProperty.fromMap({
                WidgetState.hovered: MzRowDecoration(color: _green),
                WidgetState.any: MzRowDecoration(color: _red),
              }),
            ),
            1 => const MzRowStyle(
              overlay: WidgetStateProperty.fromMap({
                WidgetState.selected: MzRowDecoration(color: _green),
              }),
            ),
            _ => null,
          },
          theme: const MzTableThemeData(
            rowDecoration: WidgetStateProperty.fromMap({
              WidgetState.hovered: MzRowDecoration(color: _blue),
            }),
          ),
        ),
      );
      expect(_fills(tester, 0), contains(_red));
      expect(_fills(tester, 0), isNot(contains(_green)));
      expect(_fills(tester, 1), contains(_green));
      // Rows the style leaves alone keep the theme's looks.
      expect(_fills(tester, 2), isNot(contains(_red)));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(dataRow(0)));
      await tester.pump();
      // The hovered base.
      expect(_fills(tester, 0), contains(_green));
      // A row the style leaves alone takes the theme's hover.
      await mouse.moveTo(tester.getCenter(dataRow(2)));
      await tester.pump();
      expect(_fills(tester, 2), contains(_blue));
      // The overlay leaves hover null: the theme's hover layer stays. (The
      // pressed layer, WidgetState.pressed, is left out: no row is ever
      // pressed, see the ledger.)
      await mouse.moveTo(tester.getCenter(dataRow(0)));
      await tester.pump();
      expect(_fills(tester, 0), containsAll([_green, _blue]));
    });

    testWidgets('a new row style reaches the mounted rows', (tester) async {
      final seen = <String>[];
      Future<void> pump(String theme) => pumpApp(
        tester,
        _m9Table(
          row: (index) {
            seen.add(theme);
            return null;
          },
        ),
      );
      await pump('light');
      expect(seen, contains('light'));
      seen.clear();
      await pump('dark');
      expect(tester.takeException(), isNull);
      expect(seen, contains('dark'));
      expect(seen, isNot(contains('light')));
    });

    testWidgets('a highlighted row shows the theme highlighted look', (
      tester,
    ) async {
      await pumpApp(
        tester,
        _m9Table(
          row: (index) =>
              index == 1 ? const MzRowStyle(highlighted: true) : null,
          theme: const MzTableThemeData(
            rowDecoration: WidgetStateProperty.fromMap({
              MzTableState.highlighted: MzRowDecoration(color: _green),
            }),
          ),
        ),
      );
      expect(_fills(tester, 1), contains(_green));
      expect(_fills(tester, 0), isNot(contains(_green)));
    });

    testWidgets('state text styles and the row style text merge', (
      tester,
    ) async {
      await pumpApp(
        tester,
        _m9Table(
          selected: const {0},
          row: (index) => index == 0
              ? const MzRowStyle(
                  textStyle: WidgetStatePropertyAll(TextStyle(color: _red)),
                )
              : null,
          theme: const MzTableThemeData(
            rowTextStyle: WidgetStateProperty.fromMap({
              WidgetState.selected: TextStyle(fontWeight: FontWeight.bold),
            }),
          ),
        ),
      );
      final selected = _text(tester, 0);
      expect(selected.fontWeight, FontWeight.bold);
      expect(selected.color, _red);
      expect(_text(tester, 1).fontWeight, isNot(FontWeight.bold));
    });

    testWidgets("the row text style resolves a row's states together, "
        'table states included', (tester) async {
      await pumpApp(
        tester,
        _m9Table(
          selected: const {0, 2},
          row: (index) =>
              index < 2 ? const MzRowStyle(highlighted: true) : null,
          theme: MzTableThemeData(
            rowTextStyle: WidgetStateProperty.fromMap({
              WidgetState.selected & MzTableState.highlighted: const TextStyle(
                color: _red,
              ),
              MzTableState.highlighted: const TextStyle(color: _green),
              WidgetState.selected: const TextStyle(color: _blue),
            }),
          ),
        ),
      );
      // Row 0 is selected and highlighted, 1 highlighted only, 2 selected
      // only.
      expect(_text(tester, 0).color, _red);
      expect(_text(tester, 1).color, _green);
      expect(_text(tester, 2).color, _blue);
      expect(_text(tester, 3).color, isNot(anyOf(_red, _green, _blue)));
    });

    testWidgets("a painted cell is read by its column's semanticsText", (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pumpApp(
          tester,
          _m9Table(
            columns: [
              MzColumn(
                id: 'ann',
                width: const MzColumnWidth.fixed(100),
                text: (i) => i == 0 ? 'yes' : 'no',
                semanticsText: (context, i) =>
                    i == 0 ? 'checked' : 'not checked',
              ),
            ],
          ),
        );
        expect(find.semantics.byLabel('checked'), findsOneWidget);
        expect(find.semantics.byLabel('not checked'), findsWidgets);
        expect(find.semantics.byLabel('yes'), findsNothing);
      });
    });

    testWidgets('a column with only a value paints it formatted', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pumpApp(
          tester,
          _m9Table(
            columns: [
              MzColumn(
                id: 'plain',
                width: const MzColumnWidth.fixed(100),
                value: (i) => i * 10,
              ),
              MzColumn(
                id: 'formatted',
                width: const MzColumnWidth.fixed(100),
                value: (i) => 'v$i',
                format: (value) => '<$value>',
              ),
            ],
          ),
        );
        expect(find.semantics.byLabel('30'), findsOneWidget);
        expect(find.semantics.byLabel('<v1>'), findsOneWidget);
      });
    });

    // Contract A5: each table build updates every row on screen once (as
    // `ListView.builder` builds its visible children); a new foreground
    // builder adds no build of its own.
    testWidgets('a new foreground builder builds each row once per build', (
      tester,
    ) async {
      // A progress overlay: the table keeps one foreground, which shows the
      // progress while its rows load.
      var built = 0;
      var loading = false;
      late StateSetter setState;
      final columns = <MzColumnNode>[
        MzColumn(
          id: 'built',
          width: const MzColumnWidth.fixed(100),
          cellBuilder: (context, cell) {
            built++;
            return Text('row ${cell.row}');
          },
        ),
      ];
      // The same rows each build (the legacy list of the same rows): an
      // MzTable.builder's callbacks are new each build, which builds its
      // rows again, as a SliverChildBuilderDelegate's.
      final rows = MzTableBuilderDelegate(rowCount: 5, rowKey: (i) => i);
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, set) {
            setState = set;
            return MzTable(
              delegate: rows,
              columns: columns,
              itemExtent: 30,
              // A new function each build, as an app writes it inline.
              foregroundBuilder: (context) =>
                  loading ? const Text('reloading') : const SizedBox.shrink(),
            );
          },
        ),
      );
      built = 0;
      setState(() => loading = true);
      await tester.pump();
      expect(find.text('reloading'), findsOneWidget);
      setState(() => loading = false);
      await tester.pump();
      expect(find.text('reloading'), findsNothing);
      // Two table builds, five rows on screen.
      expect(built, 2 * 5);
    });
  });

  group('size modes', () {
    /// The height a group row takes when it measures.
    Future<double> measuredGroupRow(WidgetTester tester) async {
      await _m10Pump(tester);
      return _height(tester, groupRow('g0'));
    }

    testWidgets('(1) one fixed extent: data rows take it, pinned group '
        'rows measure, group rows that scroll take it too', (tester) async {
      final measured = await measuredGroupRow(tester);
      await _m10Pump(tester, itemExtent: 36);
      expect(_height(tester, dataRow(1)), 36);
      expect(_height(tester, groupRow('g0')), measured);
      await _m10Pump(tester, itemExtent: 36, pinned: false);
      expect(_height(tester, groupRow('g0')), 36);
    });

    testWidgets('(2) a per-row extent builder, group rows included', (
      tester,
    ) async {
      await _m10Pump(
        tester,
        itemExtentBuilder: (r) => _isGroup(r) ? 24 : 30.0 + r,
      );
      expect(_height(tester, groupRow('g0')), 24);
      expect(_height(tester, dataRow(1)), 31);
      expect(_height(tester, dataRow(2)), 32);
    });

    testWidgets('(3) the app estimates reach the list', (tester) async {
      await _m10Pump(
        tester,
        estimatedItemExtent: 50,
        estimatedGroupRowExtent: 28,
      );
      final layout =
          tester.widget<MzSliver>(find.byType(MzSliver)).layout as MzListLayout;
      expect(layout.estimatedItemExtent, 50);
      expect(layout.estimatedHeaderExtent, 28);
      // The rows still measure.
      expect(_height(tester, dataRow(1)), 50);
    });

    testWidgets('(4) some rows declared, some measured', (tester) async {
      final measured = await measuredGroupRow(tester);
      await _m10Pump(
        tester,
        // Group rows and odd rows measure.
        itemExtentBuilder: (r) => _isGroup(r) || r.isOdd ? null : 36,
      );
      expect(_height(tester, groupRow('g0')), measured);
      expect(_height(tester, dataRow(1)), 50);
      expect(_height(tester, dataRow(2)), 36);
    });

    testWidgets(
      'hovering row 4 with setState in onCellHover then shrinking to 2 rows '
      'clears hover post-frame without sync build crash (#95); textCache '
      'clears on 0 rows (#11); static helpers maybePlanOf, '
      'horizontalPositionOf, focusModeOf, mzTableCursorRowOf',
      (tester) async {
        var count = 5;
        MzTableVicinity? lastHover;
        MzColumnPlan? seenPlan;
        ScrollPosition? seenPos;
        MzCellFocusMode? seenMode;
        int? seenCursorRow;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    width: 400,
                    height: 300,
                    child: MzTable.builder(
                      rowCount: count,
                      rowKey: (i) => 'r$i',
                      navigation: const MzTableNavigation.cells(),
                      gestures: MzTableGestures(
                        onCellHover: (v) => setState(() => lastHover = v),
                      ),
                      columns: [
                        MzColumn(
                          id: 'a',
                          width: const MzColumnWidth.fixed(150),
                          cellBuilder: (ctx, cell) {
                            if (cell.row == 0) {
                              seenPlan = MzSliverTable.maybePlanOf(ctx);
                              seenPos = MzSliverTable.horizontalPositionOf(ctx);
                              seenMode = MzSliverTable.focusModeOf(ctx);
                              seenCursorRow = mzTableCursorRowOf(ctx);
                            }
                            return Text('r${cell.row}');
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(seenPlan, isNotNull);
        expect(seenPos, isNotNull);
        expect(seenMode, MzCellFocusMode.cell);
        expect(seenCursorRow, isNull);

        // Hover row 4.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await tester.pump();
        await mouse.moveTo(tester.getCenter(find.text('r4')));
        await tester.pump();
        expect(lastHover?.row, 4);

        // Shrink rows from 5 -> 2 while hovering row 4 (#95).
        rebuild(() => count = 2);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(lastHover, isNull);

        // Drop rowCount to 0 -> triggers textCache.clear() (#11 P2 #9).
        rebuild(() => count = 0);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ChangeNotifier delegate removing edited row sets draft.inBuild (#98)',
      (tester) async {
        final rows = _KeyedLiveRows(['a', 'b', 'c']);
        addTearDown(rows.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 200,
                child: MzTable(
                  delegate: rows,
                  editing: MzTableEditing(onEdit: (_) {}),
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => rows.names[i],
                      editor: (_, cell, draft) =>
                          MzCellTextEditor(cell: cell, draft: draft),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MzTable));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        await tester.pump();
        // Remove all rows via ChangeNotifier notification while editing (#98).
        rows.replace(const <String>[]);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'mzTableCursorRowOf, performance asserts, and revealHeaderCell fallback',
      (tester) async {
        expect(
          () => MzTablePerformance.engine(columnCacheExtent: -1),
          throwsAssertionError,
        );
        expect(
          () => MzTablePerformance.engine(textCacheSize: -1),
          throwsAssertionError,
        );
        final ctrl = MzTableController();
        final vScroll = ScrollController();
        final hScroll = ScrollController();
        addTearDown(() {
          ctrl.dispose();
          vScroll.dispose();
          hScroll.dispose();
        });
        int? cursorRow;
        var boxHeight = 140.0;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return SizedBox(
                width: 300,
                height: boxHeight,
                child: MzTable.builder(
                  controller: ctrl,
                  autofocus: true,
                  verticalDetails: ScrollableDetails.vertical(
                    controller: vScroll,
                  ),
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: hScroll,
                  ),
                  rowCount: 40,
                  rowKey: (i) => 'r$i',
                  header: const MzTableHeader(pinned: false),
                  footer: const MzTableFooter.totals(
                    label: 'Total',
                    labelColumn: 'c0',
                    totals: {},
                  ),
                  navigation: const MzTableNavigation.cells(),
                  columns: [
                    for (var i = 0; i < 8; i++)
                      MzColumn(
                        id: 'c$i',
                        title: 'C$i',
                        width: const MzColumnWidth.fixed(100),
                        text: (r) => '$i-$r',
                        cellBuilder: i == 0
                            ? (ctx, v) {
                                cursorRow = mzTableCursorRowOf(ctx);
                                return Text('cell-${v.row}');
                              }
                            : null,
                      ),
                  ],
                ),
              );
            },
          ),
        );
        // Activate cursor and rebuild so mzTableCursorRowOf resolves row 1.
        ctrl.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 'r1',
          column: 'c0',
        );
        rebuild(() => boxHeight = 90);
        await tester.pumpAndSettle();
        expect(cursorRow, 1);

        // Scroll unpinned header off-screen and focus header cell on col 0.
        vScroll.jumpTo(500);
        await tester.pumpAndSettle();
        ctrl.cursor.value = const MzCellPosition.header(column: 'c0');
        await tester.pumpAndSettle();
        // ArrowRight on off-screen header calls revealHeaderCell fallback
        // through the mounted data row.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(ctrl.cursor.value?.column, 'c1');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'rowOf standIn when keyed row changes kind, didUpdateWidget _followsData '
      'assert, and _MzBoundedSlot maxHeight update',
      (tester) async {
        // 1. Keyed row changes from data row to group row while cursor with
        // handsFocusOn points at it -> rowOf(standIn: true) finds stand-in.
        var asGroup = false;
        var editable = false;
        late StateSetter rebuild;
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final rows = MzTableBuilderDelegate(
          rowCount: 3,
          rowKey: (i) => 'k$i',
          indexOfRowKey: (k) => int.tryParse((k as String).substring(1)),
          rowKindAt: (i) => asGroup && i == 1
              ? const MzTableRowKind.group(level: 0)
              : MzTableRowKind.row,
          groupAt: (i) => asGroup && i == 1
              ? const MzTableGroup(
                  key: 'g1',
                  columnId: 'a',
                  value: 'G1',
                  depth: 0,
                  count: 1,
                  collapsed: false,
                )
              : null,
        );
        int? seenCursorRow;
        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable(
                controller: ctrl,
                delegate: rows,
                grouping: const MzTableGrouping(pinned: false),
                navigation: const MzTableNavigation.cells(),
                editing: editable ? MzTableEditing(onEdit: (_) {}) : null,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(120),
                    cellBuilder: (ctx, cell) {
                      seenCursorRow = mzTableCursorRowOf(ctx);
                      return Text('r${cell.row}');
                    },
                  ),
                ],
              );
            },
          ),
        );
        ctrl.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 'k1',
          column: 'a',
        );
        // Same delegate, toggling editing triggers _followsData assert in
        // didUpdateWidget (generation == stamp) and asGroup triggers standIn.
        rebuild(() {
          asGroup = true;
          editable = true;
        });
        await tester.pumpAndSettle();
        // Set cursor to the now-group row 1 so mzTableCursorRowOf hits
        // rowOf(standIn: true) with last.$2 == 1 and own == null.
        ctrl.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 'k1',
          column: 'a',
        );
        rebuild(() {});
        await tester.pumpAndSettle();
        expect(seenCursorRow, isNotNull);

        // 2. _MzBoundedSlot updates maxHeight when container height changes
        // under emptyHasScrollBody: true + footer.
        var boxH = 80.0;
        late StateSetter rebuildEmpty;
        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuildEmpty = setState;
              return SizedBox(
                width: 300,
                height: boxH,
                child: MzTable.builder(
                  rowCount: 0,
                  columns: [
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(120),
                      text: (_) => '',
                    ),
                  ],
                  emptyHasScrollBody: true,
                  emptyBuilder: (_) => const Text('Empty'),
                  footer: MzTableFooter(
                    cellBuilder: (_, _) => const Text('Foot'),
                  ),
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        final slot = tester.allRenderObjects.firstWhere(
          (r) => r.runtimeType.toString() == '_RenderMzBoundedSlot',
        );
        final h1 = (slot as dynamic).maxHeight as double;
        rebuildEmpty(() => boxH = 160.0);
        await tester.pumpAndSettle();
        final h2 = (slot as dynamic).maxHeight as double;
        expect(h2, greaterThan(h1));
      },
    );

    testWidgets(
      'shrinking rowCount below hovered tree guide defers onGuideHover(null, '
      'null) without setState-during-build and guards dispose/re-hover',
      (tester) async {
        // 1. didUpdateWidget path: parent calls setState inside onGuideHover.
        int? hovered;
        final events = <(int?, int?)>[];
        var rowCount = 10;
        late StateSetter rebuildParent;

        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuildParent = setState;
              return MzTable.builder(
                rowCount: rowCount,
                rowKey: (i) => i,
                itemExtent: 30,
                treeAt: (i) => MzTreeNode(
                  depth: i == 0 ? 0 : 1,
                  hasChildren: i == 0,
                  expanded: i == 0,
                ),
                tree: MzTableTree(
                  guides: MzTreeGuides.solid(
                    onGuideHover: (i, l) {
                      setState(() {
                        hovered = i;
                        events.add((i, l));
                      });
                    },
                  ),
                ),
                columns: [
                  MzColumn(
                    id: 'name',
                    title: 'Name',
                    width: const MzColumnWidth.fixed(200),
                    text: (i) => 'Row $i',
                  ),
                ],
              );
            },
          ),
          size: const Size(300, 400),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getRect(dataRow(9)).center);
        await tester.pump();
        expect(hovered, 9);

        // Shrink rowCount from 10 to 5 via setState -> didUpdateWidget must
        // NOT invoke onGuideHover synchronously during build.
        rebuildParent(() => rowCount = 5);
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pump();
        expect(hovered, isNull);
        expect(events.last, (null, null));

        // 2. Unmounting before the deferred post-frame callback runs must NOT
        // invoke onGuideHover or throw setState-after-dispose.
        final delegate = _TreeLiveRows(10);
        addTearDown(delegate.dispose);
        var hostMounted = true;
        var calledAfterDispose = false;
        int? liveHovered;

        Widget buildLiveHost() => MzTable(
          delegate: delegate,
          itemExtent: 30,
          tree: MzTableTree(
            guides: MzTreeGuides.solid(
              onGuideHover: (i, l) {
                if (!hostMounted) calledAfterDispose = true;
                liveHovered = i;
              },
            ),
          ),
          columns: [
            MzColumn(
              id: 'name',
              title: 'Name',
              width: const MzColumnWidth.fixed(200),
              text: (i) => 'Row $i',
            ),
          ],
        );

        await pumpApp(tester, buildLiveHost(), size: const Size(300, 400));
        await mouse.moveTo(tester.getRect(dataRow(9)).center);
        await tester.pump();
        expect(liveHovered, 9);

        // Shrink delegate (queues post-frame callback), then immediately
        // unmount before the callback fires.
        delegate.setCount(5);
        hostMounted = false;
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
        expect(calledAfterDispose, isFalse);

        // 3. Re-hovering another row before the deferred callback runs must
        // NOT be clobbered by a stale (null, null) callback.
        hostMounted = true;
        delegate.setCount(10);
        await pumpApp(tester, buildLiveHost(), size: const Size(300, 400));
        await mouse.moveTo(tester.getRect(dataRow(9)).center);
        await tester.pump();
        expect(liveHovered, 9);

        delegate.setCount(5);
        await mouse.moveTo(tester.getRect(dataRow(2)).center);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(liveHovered, 2);
      },
    );
  });
}

class _TreeLiveRows extends MzTableDelegate with ChangeNotifier {
  _TreeLiveRows(this._count);
  int _count;

  void setCount(int next) {
    _count = next;
    notifyListeners();
  }

  @override
  int get rowCount => _count;

  @override
  Object? rowKey(int row) => row;

  @override
  MzTreeNode? treeAt(int row) => MzTreeNode(
    depth: row == 0 ? 0 : 1,
    hasChildren: row == 0,
    expanded: row == 0,
  );
}

/// A delegate the test changes in place and that notifies, as a
/// `DataTableSource` does.
class _LiveRows extends MzTableDelegate with ChangeNotifier {
  _LiveRows(this.names);

  List<String> names;

  void replace(List<String> next) {
    names = next;
    notifyListeners();
  }

  @override
  int get rowCount => names.length;
}

class _KeyedLiveRows extends _LiveRows {
  _KeyedLiveRows(super.names);

  @override
  Object? rowKey(int row) => names[row];
}

Widget _sliver(MzSliverTable table, {ScrollController? vertical}) =>
    CustomScrollView(controller: vertical, slivers: [table]);

int _number(int i) => 1;

/// Rows that are the same object on every build.
class _SameRows extends MzTableDelegate {
  const _SameRows();

  @override
  int get rowCount => 30;
}

/// A widget cell holding an editor (its own text controller), which
/// records each mount.
class _OpenCell extends StatefulWidget {
  const _OpenCell({required this.row, required this.mounts});

  final int row;
  final List<int> mounts;

  @override
  State<_OpenCell> createState() => _OpenCellState();
}

class _OpenCellState extends State<_OpenCell> {
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.mounts.add(widget.row);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(controller: _text);
}

// --- Helpers from mz_sliver_table_app_builders_test.dart ---
RenderMzTableRow _footer(WidgetTester tester) =>
    tester.renderObject<RenderMzTableRow>(footerRow());

// --- Helpers from mz_sliver_table_columns_in_place_test.dart ---
class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final List<int> ids = [for (var i = 0; i < 6; i++) i];

  // The app keeps one list and edits it in place.
  late final List<MzColumnNode> columns = [
    for (final id in ['a', 'b', 'c'])
      MzColumn(
        id: id,
        title: id.toUpperCase(),
        width: const MzColumnWidth.fixed(100),
        text: (i) => '$id${ids[i]}',
        editor: textEditor,
      ),
  ];

  void setHidden(String id, {required bool hidden}) => setState(() {
    final i = columns.indexWhere((c) => (c as MzColumn).id == id);
    columns[i] = (columns[i] as MzColumn).copyWith(hidden: hidden);
  });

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
            itemExtent: 30,
            columns: columns,
            editing: MzTableEditing(onEdit: (_) {}),
          ),
        ),
      ),
    ),
  );
}

// --- Helpers from mz_sliver_table_forms_test.dart ---
const _rowHeight = 30.0;
const _columnWidth = 100.0;

/// Ten columns of `r<row> c<column>`, the first [leading] pinned leading
/// and the last [trailing] pinned trailing.
List<MzColumnNode> _columns({
  int leading = 0,
  int trailing = 0,
  List<int>? rows,
}) => [
  for (var c = 0; c < 10; c++)
    MzColumn(
      id: c,
      title: 'C$c',
      width: const MzColumnWidth.fixed(_columnWidth),
      pin: c < leading
          ? MzColumnPin.leading
          : c >= 10 - trailing
          ? MzColumnPin.trailing
          : MzColumnPin.none,
      text: (i) => 'r${rows == null ? i : rows[i]} c$c',
    ),
];

final List<MzColumnNode> _tenColumns = _columns();

/// A table over [rows] (the legacy list form), keyed by value.
Widget _list(List<int> rows, {MzTableHeader? header = const MzTableHeader()}) =>
    MzTable(
      delegate: MzTableBuilderDelegate(
        rowCount: rows.length,
        dataVersion: rows,
        rowKey: (i) => rows[i],
        indexOfRowKey: (key) => rows.indexOf(key as int),
      ),
      columns: _columns(rows: rows),
      itemExtent: _rowHeight,
      header: header,
    );

Future<void> _pump(
  WidgetTester tester,
  Widget table, {
  TextDirection direction = TextDirection.ltr,
}) async {
  tester.view
    ..physicalSize = const Size(600, 400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Scaffold(body: table),
      ),
    ),
  );
}

/// The data rows on screen, by row key (by index when they have none),
/// with their rects.
Map<Object, Rect> _rows(WidgetTester tester) => {
  for (final element in find.byType(RawMzTableRow).evaluate())
    if (element.widget case final RawMzTableRow row
        when row.role == MzTableRowRole.data)
      row.rowKey ?? row.index: tester.getRect(find.byWidget(row)),
};

/// The header row's rect.
Rect _header(WidgetTester tester) => tester.getRect(headerRow());

/// Where the header paints column [id]'s title, globally.
Rect _title(WidgetTester tester, Object id) =>
    textRect(tester, headerRow(), id)!;

// --- Helpers from mz_sliver_table_in_scroll_view_revision_test.dart ---
const _selected = Color(0xFF00FF00);
const _focused = Color(0xFF0000FF);

// --- Helpers from mz_sliver_table_in_scroll_view_test.dart ---
final List<String> _names = [for (var i = 0; i < 50; i++) 'row$i'];

final _m5Columns = <MzColumnNode>[
  MzColumn(
    id: 'id',
    width: const MzColumnWidth.fixed(80),
    pin: MzColumnPin.leading,
    headerBuilder: (_) => const Text('ID'),
    cellBuilder: (_, cell) => Text('id-${cell.row}'),
  ),
  for (var c = 0; c < 8; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(150),
      headerBuilder: (_) => Text('Col $c'),
      cellBuilder: (_, cell) => Text('${_names[cell.row]}-$c'),
    ),
];

const _style = MzTableThemeData(
  dataRowHeight: 40,
  headerTheme: MzTableRowThemeData(height: 40),
);

/// The caller's scroll view: a leading sliver, a group label, then the
/// table's rows.
Widget _body(Widget table) => CustomScrollView(
  slivers: [
    const SliverToBoxAdapter(child: Text('leading sliver')),
    const SliverToBoxAdapter(child: Text('Group A')),
    table,
  ],
);

Widget _host(Widget table, {MzTableThemeData style = _style}) => MaterialApp(
  home: Scaffold(
    body: SizedBox(
      width: 600,
      height: 400,
      child: MzTableTheme(data: style, child: table),
    ),
  ),
);

Widget _table({
  int count = 50,
  MzTableHeader? header = const MzTableHeader(),
  ScrollController? side,
}) => MzSliverTable.builder(
  rowCount: count,
  rowKey: (i) => i,
  indexOfRowKey: (key) => key as int,
  columns: _m5Columns,
  header: header,
  horizontalDetails: ScrollableDetails.horizontal(controller: side),
);

// --- Helpers from mz_sliver_table_looks_test.dart ---
const _m6RowHeight = 30.0;
const _m6ColumnWidth = 100.0;

List<MzColumnNode> _m6Columns([int count = 10, int leading = 0]) => [
  for (var c = 0; c < count; c++)
    MzColumn(
      id: c,
      title: 'C$c',
      width: const MzColumnWidth.fixed(_m6ColumnWidth),
      pin: c < leading ? MzColumnPin.leading : MzColumnPin.none,
      text: (row) => 'r$row c$c',
    ),
];

final List<MzColumnNode> _m6TenColumns = _m6Columns();

Future<void> _m6Pump(WidgetTester tester, Widget table) async {
  tester.view
    ..physicalSize = const Size(600, 400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: table)));
}

/// The data rows on screen, by index, with their rects.
Map<int, Rect> _m6Rows(WidgetTester tester) => {
  for (final element in find.byType(RawMzTableRow).evaluate())
    if (element.widget case final RawMzTableRow row
        when row.role == MzTableRowRole.data)
      row.index: tester.getRect(find.byWidget(row)),
};

/// Where the header paints column [id]'s title, globally.
Rect _m6Title(WidgetTester tester, Object id) =>
    textRect(tester, headerRow(), id)!;

Widget _scrolling(ScrollController horizontal, {ScrollPhysics? physics}) =>
    MzTable.builder(
      rowCount: 100,
      columns: _m6TenColumns,
      itemExtent: _m6RowHeight,
      horizontalDetails: ScrollableDetails.horizontal(
        controller: horizontal,
        physics: physics,
      ),
    );

// --- Helpers from mz_sliver_table_navigation_default_test.dart ---
final _m7Columns = <MzColumnNode>[
  MzColumn(id: 'a', width: const MzColumnWidth.fixed(100), text: (i) => 'a$i'),
];

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

// --- Helpers from mz_sliver_table_row_builds_test.dart ---
/// Counts the builds of each person's row: its widget cell builds with
/// the row.
final class _Builds {
  _Builds(this.rows);

  /// The rows the table shows, as the cells read them.
  List<Person> Function() rows;

  final counts = <int, int>{};

  late final List<MzColumnNode> columns = [
    MzColumn(
      id: 'name',
      title: 'Name',
      width: const MzColumnWidth.fixed(100),
      text: (i) => rows()[i].name,
    ),
    MzColumn(
      id: 'built',
      title: 'Built',
      width: const MzColumnWidth.fixed(100),
      cellBuilder: (context, cell) {
        final person = rows()[cell.row];
        counts[person.id] = (counts[person.id] ?? 0) + 1;
        return Text('built ${person.name}');
      },
    ),
  ];

  /// The ids of the rows built since the last call, each of which built
  /// once (contract A5: one build per row on screen per table build).
  Set<int> take() {
    expect(counts.values, everyElement(1), reason: '$counts');
    return clear();
  }

  /// The ids of the rows built since the last call (the mount's frames
  /// may build a row more than once).
  Set<int> clear() {
    final built = counts.keys.toSet();
    counts.clear();
    return built;
  }
}

/// [rows] keyed by id, a row's revision its person (the legacy list).
MzTableDelegate _m8List(List<Person> rows) => MzTableBuilderDelegate(
  rowCount: rows.length,
  rowKey: (i) => rows[i].id,
  indexOfRowKey: (key) => rows.indexWhere((p) => p.id == key),
);

/// Rows a test changes in place, versioned.
class _InPlaceRows extends MzTableDelegate {
  List<int> rows = [1, 2, 3];
  int version = 0;

  @override
  int get rowCount => rows.length;

  @override
  Object? rowKey(int index) => rows[index];

  @override
  int? indexOfRowKey(Object key) => switch (rows.indexOf(key as int)) {
    -1 => null,
    final index => index,
  };

  @override
  Object? get dataVersion => version;
}

// --- Helpers from mz_sliver_table_row_looks_test.dart ---
const _red = Color(0xffd01010);
const _green = Color(0xff10a010);
const _blue = Color(0xff1010d0);

final _m9Columns = [
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(100),
    text: (i) => 'n$i',
  ),
  MzColumn(id: 'age', width: const MzColumnWidth.fixed(100), text: (i) => '$i'),
];

Widget _m9Table({
  MzRowStyle? Function(int index)? row,
  Set<Object> selected = const {},
  MzTableThemeData? theme,
  List<MzColumnNode>? columns,
}) {
  final table = Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 300,
      height: 300,
      child: MzTable.builder(
        rowCount: 5,
        rowKey: (i) => i,
        indexOfRowKey: (key) => key as int,
        itemExtent: 30,
        columns: columns ?? _m9Columns,
        style: MzTableStyle(row: row),
        selection: MzTableSelection.rows(
          selected: MzSelectedRows(selected),
          onChanged: (_) {},
        ),
      ),
    ),
  );
  return theme == null ? table : MzTableTheme(data: theme, child: table);
}

/// The colors data row [row] fills, in paint order.
List<Color> _fills(WidgetTester tester, int row) {
  final fills = <Color>[];
  expect(
    renderRow(tester, dataRow(row)),
    paints..everything((method, args) {
      if (method == #drawRect &&
          args.length == 2 &&
          args[1] is Paint &&
          (args[1] as Paint).style == PaintingStyle.fill) {
        fills.add(Color((args[1] as Paint).color.toARGB32()));
      }
      if (method == #drawRRect &&
          args.length == 2 &&
          args[1] is Paint &&
          (args[1] as Paint).style == PaintingStyle.fill) {
        fills.add(Color((args[1] as Paint).color.toARGB32()));
      }
      return true;
    }),
  );
  return fills;
}

/// The text style data row [row] paints its cell [column] in.
TextStyle _text(WidgetTester tester, int row, [Object column = 'name']) =>
    renderRow(tester, dataRow(row)).debugTextStyles[column]!;

// --- Helpers from mz_sliver_table_size_modes_test.dart ---
/// Groups of a group row and 4 data rows.
final _entries = <Object?>[
  for (var g = 0; g < 20; g++) ...[
    tableGroup('g$g', count: 4),
    for (var i = 0; i < 4; i++) 'r$g-$i',
  ],
];

bool _isGroup(int row) => _entries[row] is MzTableGroup;

/// Data rows that size to their cell: 50 px.
final _m10Columns = <MzColumnNode>[
  MzColumn(
    id: 'region',
    width: const MzColumnWidth.fixed(150),
    drivesHeight: true,
    cellBuilder: (_, cell) =>
        SizedBox(height: 50, child: Text('${_entries[cell.row]}')),
  ),
];

Future<void> _m10Pump(
  WidgetTester tester, {
  double? itemExtent,
  MzTableItemExtentBuilder? itemExtentBuilder,
  double? estimatedItemExtent,
  double? estimatedGroupRowExtent,
  bool pinned = true,
}) => pumpGrouped(
  tester,
  MzTable(
    delegate: GroupedRows(_entries),
    columns: _m10Columns,
    header: null,
    grouping: MzTableGrouping(pinned: pinned),
    itemExtent: itemExtent,
    itemExtentBuilder: itemExtentBuilder,
    estimatedItemExtent: estimatedItemExtent,
    estimatedGroupRowExtent: estimatedGroupRowExtent,
  ),
);

double _height(WidgetTester tester, Finder row) => tester.getSize(row).height;
