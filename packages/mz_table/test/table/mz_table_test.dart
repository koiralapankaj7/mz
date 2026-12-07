import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderCustomPaint, ViewportOffset;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzMountPacing, MzSliver;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column_resizing_handles.dart'
    show MzResizeHandles;
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart'
    show kMzFilterTypingDelay;
import 'package:mz_table/src/pinning/mz_strip_labels.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart'
    show MzTableRowRole, RenderMzTableRow;
import 'package:mz_table/src/rows/mz_table_app_row.dart'
    show MzRowDecorationInset;
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart'
    show MzTableScrollbarStrip;
import 'package:mz_table/src/table/mz_table.dart';

import '../support/table_harness.dart';

void main() {
  group('mz table', () {
    testWidgets('shows the header and the rows', (tester) async {
      await tester.pumpWidget(
        _app(MzTable.builder(rowCount: 1000, columns: _columns)),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(MzTable), findsOneWidget);
    });
  });

  group('body rows layout', () {
    testWidgets('itemExtentBuilder sizes each item row', (tester) async {
      await _pump(
        tester,
        MzTableTheme.merge(
          data: const MzTableThemeData(dataRowHeight: 40),
          child: MzTable.builder(
            rowCount: _rows.length,
            rowKey: (i) => _rows[i].id,
            columns: _m1Columns,
            itemExtentBuilder: (i) => _rows[i].tall ? 80 : 40,
          ),
        ),
      );
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('row 2') - top('row 1'), 80);
      expect(top('row 1') - top('row 0'), 40);
    });

    testWidgets('rows without an extent size rows to their wrapped text', (
      tester,
    ) async {
      final columns = <MzColumnNode>[
        MzColumn(
          id: 'name',
          width: const MzColumnWidth.fixed(120),
          text: (i) => _rows[i].tall
              ? 'a long note that wraps over lines'
              : _rows[i].name,
          maxLines: null,
        ),
        MzColumn(
          id: 'id',
          width: const MzColumnWidth.fixed(60),
          text: (i) => 'id ${_rows[i].id}',
          cellStyle: const MzCellStyle(
            alignment: AlignmentDirectional.topStart,
          ),
        ),
      ];
      await _pump(
        tester,
        MzTableTheme.merge(
          data: const MzTableThemeData(dataRowHeight: 40),
          child: MzTable.builder(
            rowCount: _rows.length,
            rowKey: (i) => _rows[i].id,
            // Rows without a fixed extent size to their cells.
            columns: columns,
          ),
        ),
      );
      double heightOf(int index) => tester.getSize(dataRow(index)).height;
      // Short rows keep the theme height; the wrapped row grows.
      expect(heightOf(0), 40);
      expect(heightOf(1), greaterThan(40));
      // The text is painted by the rows, which keep column windowing.
      expect(find.byType(RichText), findsNothing);
      expect(find.text('a long note that wraps over lines'), findsNothing);
    });

    testWidgets('dragging a row reports the move', (tester) async {
      final moves = <(int, int)>[];
      await _pump(
        tester,
        MzTableTheme.merge(
          data: const MzTableThemeData(dataRowHeight: 40),
          child: MzTable.builder(
            rowCount: _rows.length,
            rowKey: (i) => _rows[i].id,
            columns: _m1Columns,
            rowReordering: MzRowReordering(
              onReorder: (event) {
                if (event case MzRowReorderEnd(
                  :final from,
                  :final to,
                  move: _?,
                )) {
                  moves.add((_rows[from].id, to));
                }
              },
            ),
          ),
        ),
      );
      final start = tester.getCenter(find.text('row 0'));
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 600));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, 13));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(moves, hasLength(1));
      expect(moves.single.$1, 0);
      expect(moves.single.$2, greaterThan(0));
    });
  });

  group('box', () {
    test('MzTable and MzSliverTable describe their settings', () {
      final rows = _m2Rows(1);
      final table = MzTable(
        delegate: _data(rows),
        columns: _m2Columns(rows),
        pinning: const MzTablePinning(leadingRowCount: 1),
        itemExtent: 30,
      );
      final text = table.toDiagnosticsNode().toStringDeep();
      expect(text, contains('pinning'));
      expect(text, contains('itemExtent: 30.0'));
      expect(text, contains('leadingRowCount: 1'));
      expect(text, isNot(contains('filtering')));
      final sliver = MzSliverTable(
        delegate: _data(rows),
        columns: _m2Columns(rows),
      ).toDiagnosticsNode().toStringDeep();
      expect(sliver, contains('columns: 2'));
      expect(sliver, isNot(contains('pinning')));
    });

    testWidgets('renders header, visible rows only and a pinned footer', (
      tester,
    ) async {
      final rows = _m2Rows(100000);
      await tester.pumpWidget(
        _host(
          MzTableTheme.merge(
            data: const MzTableThemeData(
              dataRowHeight: 40,
              headerTheme: MzTableRowThemeData(height: 40),
              footerTheme: MzTableRowThemeData(height: 40),
            ),
            child: MzTable(
              columns: _m2Columns(rows),
              delegate: _data(rows),
              footer: MzTableFooter(
                cellBuilder: (_, column) => Text('total-${column.id}'),
              ),
            ),
          ),
        ),
      );
      expect(find.text('ID'), findsOneWidget);
      expect(find.text('id-0'), findsOneWidget);
      expect(find.text('id-500'), findsNothing);
      expect(find.text('total-name'), findsOneWidget);
      _vertical(tester).jumpTo(40.0 * 5000);
      await tester.pump();
      expect(find.text('id-5000'), findsOneWidget);
      // Header and footer stay pinned.
      expect(tester.getTopLeft(find.text('ID')).dy, lessThan(40));
      expect(find.text('total-name'), findsOneWidget);
    });

    testWidgets('a builder column with a sort value shows its widgets', (
      tester,
    ) async {
      final rows = _m2Rows(2);
      await tester.pumpWidget(
        _host(
          MzTableTheme.merge(
            data: _style(40),
            child: MzTable(
              columns: [
                MzColumn(
                  id: 'status',
                  width: const MzColumnWidth.fixed(120),
                  value: (i) => rows[i].id,
                  cellBuilder: (_, cell) => Text('widget ${rows[cell.row].id}'),
                ),
              ],
              delegate: _data(rows),
            ),
          ),
        ),
      );
      expect(find.text('widget 1'), findsOneWidget);
    });

    testWidgets('shows the empty builder without items', (tester) async {
      await tester.pumpWidget(
        _host(
          MzTableTheme.merge(
            data: _style(40),
            child: MzTable(
              columns: _m2Columns(const []),
              delegate: _data(const []),
              emptyBuilder: (_) => const Text('nothing here'),
            ),
          ),
        ),
      );
      expect(find.text('ID'), findsOneWidget);
      expect(find.text('nothing here'), findsOneWidget);
    });

    group('a box that only gets shorter or taller', () {
      Widget sized(ValueNotifier<double> height, Widget table) => MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: ValueListenableBuilder(
              valueListenable: height,
              builder: (_, height, child) =>
                  SizedBox(width: 600, height: height, child: child),
              child: table,
            ),
          ),
        ),
      );

      for (final count in [10000, 100000]) {
        testWidgets('lays $count rows out again and builds nothing', (
          tester,
        ) async {
          final height = ValueNotifier<double>(400);
          addTearDown(height.dispose);
          final rows = _m2Rows(count);
          await tester.pumpWidget(
            sized(
              height,
              MzTableTheme.merge(
                data: _style(40),
                child: MzTable(
                  columns: _m2Columns(rows),
                  delegate: _data(rows),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          var rebuilds = 0;
          debugOnRebuildDirtyWidget = (element, _) {
            if (element.findAncestorWidgetOfExactType<MzTable>() != null) {
              rebuilds++;
            }
          };
          addTearDown(() => debugOnRebuildDirtyWidget = null);
          for (var i = 1; i <= 10; i++) {
            height.value = 400 - 10.0 * i;
            await tester.pump();
          }
          debugOnRebuildDirtyWidget = null;
          expect(rebuilds, 0);
          expect(tester.getSize(find.byType(MzTable)).height, 300);
          // The rows still fill it: a scroll to the end shows the last row
          // at the bottom.
          final position = _vertical(tester);
          position.jumpTo(position.maxScrollExtent);
          await tester.pump();
          expect(
            tester.getBottomLeft(find.text('id-${count - 1}')).dy,
            lessThanOrEqualTo(300),
          );
        });
      }

      testWidgets('the empty body follows the height', (tester) async {
        final height = ValueNotifier<double>(400);
        addTearDown(height.dispose);
        await tester.pumpWidget(
          sized(
            height,
            MzTableTheme.merge(
              data: _style(40),
              child: MzTable(
                columns: _m2Columns(const []),
                delegate: _data(const []),
                emptyBuilder: (_) => const SizedBox.expand(child: Text('none')),
              ),
            ),
          ),
        );
        final before = tester.getSize(find.text('none')).height;
        height.value = 300;
        await tester.pump();
        expect(tester.getSize(find.text('none')).height, before - 100);
      });
    });

    testWidgets('rows follow column visibility', (tester) async {
      final rows = _m2Rows(5);
      Widget table({bool nameHidden = false}) => _host(
        MzTableTheme.merge(
          data: _style(40),
          child: MzTable(
            // The app hides the name column.
            columns: _m2Columns(rows, nameHidden: nameHidden),
            delegate: _data(rows),
          ),
        ),
      );
      await tester.pumpWidget(table());
      await tester.pumpWidget(table(nameHidden: true));
      expect(find.text('row 1'), findsNothing);
      expect(find.text('Name'), findsNothing);
      expect(find.text('id-1'), findsOneWidget);
    });

    testWidgets('new items replace rows by key', (tester) async {
      Widget table(List<_Row> items) => _host(
        MzTableTheme.merge(
          data: _style(40),
          child: MzTable(columns: _m2Columns(items), delegate: _data(items)),
        ),
      );
      await tester.pumpWidget(table(_m2Rows(3)));
      await tester.pumpWidget(table([const _Row(9, 'nine'), ..._m2Rows(3)]));
      expect(find.text('nine'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('nine')).dy,
        lessThan(tester.getTopLeft(find.text('row 0')).dy),
      );
    });
  });

  group('configure', () {
    for (final sliver in [false, true]) {
      final form = sliver ? 'sliver' : 'box';

      testWidgets('$form: columns of another shape show as the table builds', (
        tester,
      ) async {
        var title = 'Name';
        var withQty = true;
        var qtyHidden = false;
        late StateSetter rebuild;
        await tester.pumpWidget(
          _m3App(
            StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return _table(
                  sliver: sliver,
                  columns: [
                    _m3Name(title: title),
                    if (withQty) _qty(hidden: qtyHidden),
                  ],
                );
              },
            ),
          ),
        );
        expect(_titles(tester), ['Name', 'Qty']);

        rebuild(() => title = 'Label');
        await tester.pump();
        expect(_titles(tester), ['Label', 'Qty']);

        rebuild(() => withQty = false);
        await tester.pump();
        expect(_titles(tester), ['Label']);
        expect(_leaves(tester), ['name']);

        rebuild(() => withQty = true);
        await tester.pump();
        expect(_titles(tester), ['Label', 'Qty']);
        expect(tester.takeException(), isNull);

        // The app hiding a column is a build too.
        rebuild(() => qtyHidden = true);
        await tester.pump();
        expect(_titles(tester), ['Label']);
        expect(_leaves(tester), ['name']);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$form: new initial widths given to the table follow', (
        tester,
      ) async {
        Future<void> pumpTable(double initial) => tester.pumpWidget(
          _m3App(
            _table(
              sliver: sliver,
              columns: [
                _m3Name(),
                _qty(initial: initial),
              ],
            ),
          ),
        );
        await pumpTable(80);
        expect(planOf(tester).solve(_width).widthById['qty'], 80);
        await pumpTable(120);
        expect(planOf(tester).solve(_width).widthById['qty'], 120);
        expect(_leaves(tester), ['name', 'qty']);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('constraints', () {
    for (final (name, parent, words) in [
      (
        'in a horizontal scroll view',
        (Widget table) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: table,
        ),
        'unbounded width',
      ),
      (
        'in a vertical scroll view',
        (Widget table) => SingleChildScrollView(child: table),
        'unbounded height',
      ),
      ('in a Row', (Widget table) => Row(children: [table]), 'unbounded width'),
    ]) {
      testWidgets('$name: one error that says what the table needs', (
        tester,
      ) async {
        await _m4Pump(tester, parent(_m4Table()));
        expect(_reported, hasLength(1));
        final message = _reported.single.exceptionAsString();
        expect(message, contains('MzTable was given an $words'));
        // No made-up size: the smallest its constraints allow.
        final box = tester.renderObject<RenderBox>(
          find.byType(MzTable, skipOffstage: false),
        );
        expect(box.size, box.constraints.smallest);
      });
    }

    testWidgets('a shrink-wrapped table still takes an unbounded height', (
      tester,
    ) async {
      await _m4Pump(
        tester,
        SingleChildScrollView(
          // The shrink-wrapped table is its place in an unbounded height.
          child: MzTable.builder(
            rowCount: 3,
            columns: _m4Columns,
            shrinkWrap: true,
          ),
        ),
      );
      expect(_reported, isEmpty);
    });
  });

  group('empty', () {
    testWidgets('shows the empty builder under the header without rows', (
      tester,
    ) async {
      await tester.pumpWidget(
        _sized(300, _m5Table(const [], (_) => const Text('nothing'))),
      );
      expect(renderRow(tester, headerRow()).debugCellTexts['id'], 'ID');
      expect(find.text('nothing'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('nothing')).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(headerRow()).dy),
      );

      // Rows replace it; no rows bring it back.
      await tester.pumpWidget(
        _sized(300, _m5Table(const [1, 2], (_) => const Text('nothing'))),
      );
      expect(find.text('nothing'), findsNothing);
      expect(dataRow(0), findsOneWidget);
      await tester.pumpWidget(
        _sized(300, _m5Table(const [], (_) => const Text('nothing'))),
      );
      expect(find.text('nothing'), findsOneWidget);
    });

    testWidgets('without an empty builder an empty table shows the header', (
      tester,
    ) async {
      await tester.pumpWidget(_sized(300, _m5Table(const [], null)));
      expect(renderRow(tester, headerRow()).debugCellTexts['id'], 'ID');
    });

    testWidgets('the empty view keeps its own height and fills the rest', (
      tester,
    ) async {
      // A fixed row height applies to rows, not to the view shown instead of
      // them.
      const view = Key('view');
      await tester.pumpWidget(
        _sized(
          400,
          _m5Table(const [], (_) => const SizedBox(key: view, height: 200)),
        ),
      );
      expect(
        tester.getSize(find.byKey(view)).height,
        greaterThanOrEqualTo(200),
      );
    });

    testWidgets('the empty body follows the height', (tester) async {
      Widget at(double height) => _sized(
        height,
        _m5Table(const [], (_) => const SizedBox.expand(child: Text('none'))),
      );
      await tester.pumpWidget(at(400));
      final before = tester.getSize(find.text('none')).height;
      await tester.pumpWidget(at(300));
      expect(tester.getSize(find.text('none')).height, before - 100);
    });

    testWidgets('MzSliverTable.emptyBuilder shows under the header without '
        'rows, filling the rest', (tester) async {
      Widget sliver(List<int> rows) => MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              MzSliverTable.builder(
                rowCount: rows.length,
                columns: _m5Columns,
                itemExtent: 40,
                emptyBuilder: (_) =>
                    const SizedBox(height: 60, child: Text('nothing')),
              ),
              const SliverToBoxAdapter(child: Text('after')),
            ],
          ),
        ),
      );
      await tester.pumpWidget(sliver(const []));
      expect(find.text('nothing'), findsOneWidget);
      final top = tester.getTopLeft(find.text('nothing')).dy;
      expect(top, greaterThanOrEqualTo(tester.getBottomLeft(headerRow()).dy));
      // Rewritten to the contract (R17.9, §2.1: the empty view is a
      // SliverFillRemaining, hasScrollBody false by default): the view
      // fills the rest of the viewport, and the next sliver follows it
      // there, where the legacy view took its own height.
      expect(
        tester.getTopLeft(find.text('after', skipOffstage: false)).dy,
        tester.getBottomLeft(find.byType(CustomScrollView)).dy,
      );

      await tester.pumpWidget(sliver(const [1]));
      expect(find.text('nothing'), findsNothing);
      expect(dataRow(0), findsOneWidget);
    });

    // The footer follows the empty view, in the sliver form as in the box
    // form: no row lies between the header and it.
    testWidgets('MzSliverTable.emptyBuilder shows above the footer', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                MzSliverTable.builder(
                  rowCount: 0,
                  columns: _m5Columns,
                  itemExtent: 40,
                  footer: MzTableFooter(
                    cellBuilder: (_, _) => const Text('foot'),
                  ),
                  emptyBuilder: (_) =>
                      const SizedBox(height: 60, child: Text('nothing')),
                ),
                const SliverToBoxAdapter(child: Text('after')),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final view = tester.getRect(find.text('nothing'));
      expect(
        view.top,
        greaterThanOrEqualTo(tester.getBottomLeft(headerRow()).dy),
      );
      final foot = tester.getRect(find.text('foot'));
      expect(foot.top, greaterThanOrEqualTo(view.bottom));
      // The footer closes the view that fills the viewport (R17.9).
      expect(
        foot.bottom,
        tester.getBottomLeft(find.byType(CustomScrollView)).dy,
      );
      expect(
        tester.getTopLeft(find.text('after', skipOffstage: false)).dy,
        greaterThanOrEqualTo(foot.bottom),
      );
    });

    testWidgets('without status the empty body shows empty', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SizedBox(
              width: 300,
              height: 300,
              child: MzTable.builder(
                rowCount: 0,
                columns: _rowColumns,
                emptyBuilder: (_) => const Text('empty'),
              ),
            ),
          ),
        ),
      );
      expect(find.text('empty'), findsOneWidget);
      expect(find.byType(RefreshIndicator), findsNothing);
    });

    group('the empty body fills the table under the header', () {
      Widget table(
        WidgetBuilder empty, {
        double height = 300,
        MzTableFooter? footer,
        bool hasScrollBody = false,
        List<MzColumnNode> columns = _rowColumns,
        MzTableScrollbars? scrollbars,
      }) => MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: height,
              child: MzTableTheme(
                data: MzTableThemeData(
                  dataRowHeight: 40,
                  headerTheme: const MzTableRowThemeData(height: 40),
                  footerTheme: const MzTableRowThemeData(height: 30),
                  scrollbars: scrollbars,
                ),
                child: MzTable.builder(
                  rowCount: 0,
                  columns: columns,
                  emptyBuilder: empty,
                  emptyHasScrollBody: hasScrollBody,
                  footer: footer,
                ),
              ),
            ),
          ),
        ),
      );

      testWidgets('a centered view is centered in the body', (tester) async {
        await tester.pumpWidget(
          table((_) => const Center(child: Text('empty'))),
        );
        expect(tester.takeException(), isNull);
        expect(tester.getCenter(find.text('empty')).dy, 170);

        // It follows the table's height.
        await tester.pumpWidget(
          table((_) => const Center(child: Text('empty')), height: 400),
        );
        expect(tester.getCenter(find.text('empty')).dy, 220);
      });

      // The footer stays at the bottom; the view is centred between the
      // header and it.
      testWidgets('a centered view is centered above the footer', (
        tester,
      ) async {
        await tester.pumpWidget(
          table(
            (_) => const Center(child: Text('empty')),
            height: 400,
            footer: const MzTableFooter(cellBuilder: _foot),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(tester.getCenter(find.text('empty')).dy, 205);
        expect(tester.getRect(find.text('foot')).top, 370);
        expect(tester.getRect(find.text('foot')).bottom, 400);
      });

      // A screen reader hears the view as the table's one row, between the
      // header and the footer rows.
      testWidgets('the view is a row of the table', (tester) async {
        await withSemantics(tester, () async {
          await tester.pumpWidget(
            table(
              (_) => const Center(child: Text('empty')),
              footer: const MzTableFooter(cellBuilder: _foot),
            ),
          );
          expect(tester.takeException(), isNull);
          final cell = tester.getSemantics(find.text('empty'));
          expect(cell.getSemanticsData().role, SemanticsRole.cell);
          expect(cell.parent?.getSemanticsData().role, SemanticsRole.row);
          expect(
            cell.parent?.parent?.getSemanticsData().role,
            SemanticsRole.table,
          );
        });
      });

      testWidgets('a view that scrolls fills the body and scrolls itself', (
        tester,
      ) async {
        await tester.pumpWidget(
          table(
            (_) => ListView(
              key: const ValueKey('empty'),
              children: [
                for (var i = 0; i < 30; i++)
                  SizedBox(height: 20, child: Text('line $i')),
              ],
            ),
            hasScrollBody: true,
          ),
        );
        expect(tester.takeException(), isNull);
        final empty = find.byKey(const ValueKey('empty'));
        expect(tester.getTopLeft(empty).dy, 40);
        expect(tester.getBottomLeft(empty).dy, 300);
        await tester.drag(empty, const Offset(0, -100));
        await tester.pump();
        expect(tester.getTopLeft(empty).dy, 40);
        expect(tester.getTopLeft(find.text('line 5')).dy, lessThan(140));
      });

      // A short table: less room than a row under the header. A view that
      // takes the room it gets gets just that room, above the footer.
      for (final withFooter in [false, true]) {
        testWidgets('with less room than a row, a view gets the room left'
            '${withFooter ? ', above the footer' : ''}', (tester) async {
          const key = ValueKey('empty');
          await tester.pumpWidget(
            table(
              (_) => LayoutBuilder(
                key: key,
                builder: (context, constraints) => const Center(
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text('empty')),
                ),
              ),
              height: withFooter ? 100 : 70,
              footer: withFooter
                  ? const MzTableFooter(cellBuilder: _foot)
                  : null,
              // A layout builder cannot report its height.
              hasScrollBody: true,
            ),
          );
          expect(tester.takeException(), isNull);
          final view = tester.getRect(find.byKey(key));
          expect(view.top, 40);
          expect(view.bottom, 70);
          final text = tester.getRect(find.text('empty'));
          expect(text.bottom, lessThanOrEqualTo(70));
          if (withFooter) {
            expect(
              tester.getRect(find.text('foot')).top,
              greaterThanOrEqualTo(70),
            );
            // The footer is no layer over the view: the view takes a tap.
            final hit = tester.hitTestOnBinding(text.center);
            expect(
              hit.path.any(
                (e) => e.target == tester.renderObject(find.text('empty')),
              ),
              isTrue,
            );
          }
          // Rewritten to the contract (blueprint §2.1: the table's own
          // fill-rest sliver is gone for Flutter's SliverFillRemaining): a
          // view with a scroll body has the viewport's extent, so the table
          // scrolls the header's height away, as under a collapsing app
          // bar (the legacy table had nothing to scroll).
          final position = tester
              .state<ScrollableState>(
                find
                    .descendant(
                      of: find.byType(MzTable),
                      matching: find.byType(Scrollable),
                    )
                    .first,
              )
              .position;
          expect(position.maxScrollExtent, 40);
        });
      }

      testWidgets('a taller view takes the height it needs and the table '
          'scrolls', (tester) async {
        await tester.pumpWidget(
          table(
            (_) => const Column(
              children: [
                SizedBox(height: 400, child: Text('tall')),
                Text('end'),
              ],
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(tester.getTopLeft(find.text('tall')).dy, 40);
        await tester.drag(find.text('tall'), const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(
          tester.getBottomLeft(find.text('end')).dy,
          lessThanOrEqualTo(300),
        );
      });

      // On desktop the scrollbar strip is one of the rows under the view.
      // A view that does not scroll itself is measured (its intrinsic
      // height, SliverFillRemaining(hasScrollBody: false)), the strip with
      // it: the strip answers for its height at a width, as a RenderBox
      // does, and shows under the view while the columns overflow.
      for (final wide in [false, true]) {
        testWidgets(
          'the scrollbar strip under a view that does not scroll itself '
          '(columns ${wide ? '' : 'do not '}overflow)',
          (tester) async {
            await tester.pumpWidget(
              table(
                (_) => const Center(child: Text('empty')),
                footer: const MzTableFooter(cellBuilder: _foot),
                scrollbars: const MzTableScrollbars(
                  horizontalPlacement: MzScrollbarPlacement.inside,
                  horizontalBeforeFooter: false,
                ),
                columns: [
                  for (var c = 0; c < (wide ? 4 : 1); c++)
                    MzColumn(
                      id: 'c$c',
                      width: const MzColumnWidth.fixed(120),
                      text: _m5Name,
                    ),
                ],
              ),
            );
            expect(tester.takeException(), isNull);
            final strip = tester.getRect(find.byType(MzTableScrollbarStrip));
            expect(strip.bottom, 300);
            expect(strip.height, wide ? greaterThan(0) : 0);
            // The footer sits on the strip, the view between the header and
            // the footer.
            expect(tester.getRect(find.text('foot').first).bottom, strip.top);
            expect(
              tester.getCenter(find.text('empty')).dy,
              (40 + strip.top - 30) / 2,
            );
          },
          variant: TargetPlatformVariant.only(TargetPlatform.linux),
        );
      }
    });
  });

  group('foreground', () {
    testWidgets('starts under the header slot as it lays out, and at the top '
        'once the header goes', (tester) async {
      await tester.pumpWidget(_m6Table());
      expect(tester.getTopLeft(find.byKey(_key)).dy, 40);
      expect(tester.getSize(find.byKey(_key)), const Size(400, 260));

      await tester.pumpWidget(_m6Table(header: false));
      expect(tester.getTopLeft(find.byKey(_key)).dy, 0);
    });

    testWidgets('starts under the leading pinned rows too', (tester) async {
      await tester.pumpWidget(_m6Table(lead: 2));
      expect(tester.getTopLeft(find.byKey(_key)).dy, 100);
    });

    testWidgets('a header that scrolls away takes its part with it', (
      tester,
    ) async {
      final vertical = ScrollController();
      addTearDown(vertical.dispose);
      await tester.pumpWidget(_m6Table(pinned: false, vertical: vertical));
      expect(tester.getTopLeft(find.byKey(_key)).dy, 40);
      vertical.jumpTo(25);
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(_key)).dy, 15);
      vertical.jumpTo(200);
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(_key)).dy, 0);
    });

    testWidgets('its own widgets take the pointer, the rows the rest', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(_m6Table(onTap: () => taps++));
      await tester.tapAt(const Offset(10, 50));
      expect(taps, 1);
      // Past its widget the pointer reaches the row under it.
      bool hitsRow(Offset at) => tester
          .hitTestOnBinding(at)
          .path
          .any((entry) => entry.target is RenderMzTableRow);
      expect(hitsRow(const Offset(10, 50)), isFalse);
      expect(hitsRow(const Offset(80, 50)), isTrue);
    });

    testWidgets('fills the rows area under the header', (tester) async {
      // Ported from legacy/cells/mz_merged_cells_looks_test.dart group
      // "foreground": four 40 px rows under a 40 px header.
      Size? size;
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: MzTable.builder(
                rowCount: 4,
                rowKey: (r) => r,
                itemExtent: 40,
                header: const MzTableHeader(height: 40),
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(400),
                    text: (r) => '$r',
                  ),
                ],
                foregroundBuilder: (_) => LayoutBuilder(
                  key: _key,
                  builder: (context, constraints) {
                    size = constraints.biggest;
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.getTopLeft(find.byKey(_key)), const Offset(0, 40));
      expect(size, const Size(400, 160));
    });
  });

  group('heights', () {
    Future<void> pump(
      WidgetTester tester, {
      double Function(int item)? rowHeight,
      double? Function(int index)? rowExtent,
      bool autoRowHeight = false,
      Object? dataVersion,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 600,
              child: MzTableTheme.merge(
                data: const MzTableThemeData(dataRowHeight: 40),
                child: MzTable.builder(
                  rowCount: _items.length,
                  dataVersion: dataVersion,
                  columns: _m7Columns,
                  header: null,
                  // Rows with no extent size to their content.
                  itemExtent: rowHeight == null && rowExtent == null
                      ? (autoRowHeight ? null : 40)
                      : null,
                  itemExtentBuilder: switch ((rowHeight, rowExtent)) {
                    (final height?, _) => (i) => height(_items[i]),
                    (_, final extent?) => extent,
                    _ => null,
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );

    double topOf(WidgetTester tester, int item) =>
        tester.getTopLeft(dataRow(item)).dy;

    testWidgets('another rowHeight function', (tester) async {
      await pump(tester, rowHeight: (_) => 40);
      expect(topOf(tester, 2), 80);
      // A new function with the same heights each build reads nothing.
      await pump(tester, rowHeight: (_) => 40);
      expect(topOf(tester, 2), 80);
      await pump(tester, rowHeight: (_) => 60, dataVersion: 1);
      expect(topOf(tester, 2), 120);
    });

    testWidgets('a rowExtent function given or taken away', (tester) async {
      await pump(tester);
      expect(topOf(tester, 2), 80);
      await pump(tester, rowExtent: _rowExtent);
      expect(topOf(tester, 2), 100);
      await pump(tester);
      expect(topOf(tester, 2), 80);
    });

    testWidgets('autoRowHeight turned on and off', (tester) async {
      await pump(tester);
      expect(topOf(tester, 2), 80);
      await pump(tester, autoRowHeight: true);
      expect(topOf(tester, 2), 140);
      await pump(tester);
      expect(topOf(tester, 2), 80);
    });

    testWidgets('resizing table height updates bounded pinned header slot', (
      tester,
    ) async {
      var h = 240.0;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (_, setState) {
                rebuild = setState;
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 400,
                    height: h,
                    child: MzTable.builder(
                      rowCount: 10,
                      columns: _m7Columns,
                      itemExtent: 30,
                      pinning: const MzTablePinning(leadingRowCount: 1),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      rebuild(() => h = 160.0);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    group('measured rows at the end', () {
      // Rows of different heights that size to their content: corrections
      // for rows measured above the view do not carry it past the end of
      // its range, where it would show no rows for the frames it springs
      // back.
      late ScrollController vertical;

      setUp(() => vertical = ScrollController());
      tearDown(() => vertical.dispose());

      Widget table(List<int> items) => MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: MzTableTheme.merge(
                data: const MzTableThemeData(dataRowHeight: 30),
                child: MzTable.builder(
                  rowCount: items.length,
                  verticalDetails: ScrollableDetails.vertical(
                    controller: vertical,
                  ),
                  header: null,
                  columns: [
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(150),
                      maxLines: null,
                      // The last rows are one line, the others up to four.
                      text: (r) {
                        final i = items[r];
                        return 'r$i${i >= 1960 ? '' : '\nx' * (i % 4)}';
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      void expectAtEnd() {
        final position = vertical.position;
        expect(position.pixels, closeTo(position.maxScrollExtent, 0.01));
      }

      testWidgets('a jump to the end lands there', (tester) async {
        await tester.pumpWidget(table([for (var i = 0; i < 2000; i++) i]));
        vertical.jumpTo(vertical.position.maxScrollExtent);
        await tester.pump();
        expectAtEnd();
      });

      testWidgets('fewer rows at the end land at the new end', (tester) async {
        await tester.pumpWidget(table([for (var i = 0; i < 20000; i++) i]));
        for (var i = 0; i < 3; i++) {
          vertical.jumpTo(vertical.position.maxScrollExtent);
          await tester.pump();
        }
        await tester.pumpWidget(table([for (var i = 0; i < 2000; i += 9) i]));
        expectAtEnd();
      });
    });
  });

  group('opt in', () {
    testWidgets('a bare table has no column menu; MzColumnMenu brings it', (
      tester,
    ) async {
      await pumpApp(tester, _m8Table());
      final header = tester.getRect(headerRow());
      final at = Offset(header.left + 150, header.top + 10);
      await tester.tapAt(at, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Sort ascending'), findsNothing);

      await pumpApp(tester, _m8Table(menu: const MzColumnMenu()));
      await tester.tapAt(at, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Sort ascending'), findsOneWidget);
    });

    testWidgets('a bare table moves and resizes no column', (tester) async {
      await pumpApp(tester, _m8Table());
      final header = tester.getRect(headerRow());
      // A drag of the first header cell, then of its trailing edge.
      await _drag(
        tester,
        Offset(header.left + 50, header.top + 10),
        const Offset(120, 0),
      );
      expect(_shown(tester), ['a', 'b', 'c']);
      await _drag(
        tester,
        Offset(header.left + 99, header.top + 10),
        const Offset(60, 0),
      );
      expect(solutionOf(tester).widthById['a'], 100);
    });

    testWidgets('MzColumnReordering brings the drag; a move the app does not '
        'apply snaps back', (tester) async {
      final ends = <MzColumnReorderEnd>[];
      await pumpApp(
        tester,
        _m8Table(
          reordering: MzColumnReordering(
            onReorder: (event) {
              if (event is MzColumnReorderEnd) ends.add(event);
            },
          ),
        ),
      );
      final header = tester.getRect(headerRow());
      final g = await tester.startGesture(
        Offset(header.left + 50, header.top + 10),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(60, 0));
      await tester.pump();
      await g.moveBy(const Offset(60, 0));
      await tester.pump();
      // The table shows the move while the user makes it.
      expect(_shown(tester).first, isNot('a'));
      await g.up();
      await tester.pumpAndSettle();
      expect(ends.single.cancelled, isFalse);
      expect(ends.single.order.first, isNot('a'));
      // The app kept its order: the column shows there again.
      expect(_shown(tester), ['a', 'b', 'c']);
    });

    // Found by this port: turning column selection on after mount gave the
    // header no tap (its slot kept its build: the setting was not in its
    // revision).
    testWidgets('a header tap selects a column only with column selection', (
      tester,
    ) async {
      final ranges = <MzCellRangeChange>[];
      Widget table({required bool columns}) => MzTable.builder(
        rowCount: 20,
        columns: [
          for (final c in _m8Columns)
            c.copyWith(actions: {...c.actions, MzColumnAction.select}),
        ],
        itemExtent: 30,
        selection: MzTableSelection.cells(
          columns: columns,
          onRangeChanged: ranges.add,
        ),
      );
      Future<void> tapB() async {
        final header = renderRow(tester, headerRow());
        await tester.tapAt(
          header.localToGlobal(header.debugCellRects['b']!.center),
        );
        await tester.pump(kDoubleTapTimeout);
      }

      await pumpTable(tester, table(columns: false));
      await tapB();
      expect(ranges, isEmpty);
      await pumpTable(tester, table(columns: true));
      await tapB();
      expect(ranges.last.columns, {'b'});
    });
  });

  group('scroll view', () {
    testWidgets('restorationId, scrollBehavior and hitTestBehavior reach the '
        'scroll view', (tester) async {
      await tester.pumpWidget(
        _m9App(
          MzTable.builder(
            rowCount: 3,
            columns: _m9Columns,
            restorationId: 'orders',
            scrollBehavior: const _Behavior(),
            hitTestBehavior: HitTestBehavior.translucent,
          ),
        ),
      );
      final view = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      expect(view.restorationId, 'orders');
      expect(view.scrollBehavior, const _Behavior());
      expect(view.hitTestBehavior, HitTestBehavior.translucent);
      // The rows' own sideways scrolling gets the behavior too.
      final rowContext = tester.element(dataRow(0));
      expect(ScrollConfiguration.of(rowContext), const _Behavior());
    });

    testWidgets('the vertical scroll offset is restored', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          restorationScopeId: 'app',
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: MzTable.builder(
                rowCount: 100,
                columns: _m9Columns,
                itemExtent: 40,
                restorationId: 'orders',
                verticalDetails: ScrollableDetails.vertical(
                  controller: controller,
                ),
              ),
            ),
          ),
        ),
      );
      controller.jumpTo(400);
      await tester.pump();
      await tester.restartAndRestore();
      expect(controller.offset, 400);
    });

    testWidgets('verticalDetails must be vertical', (tester) async {
      await tester.pumpWidget(
        _m9App(
          MzTable.builder(
            rowCount: 1,
            columns: _m9Columns,
            verticalDetails: const ScrollableDetails.horizontal(),
          ),
        ),
      );
      expect(
        tester.takeException(),
        isA<AssertionError>().having(
          (e) => e.message,
          'message',
          contains('verticalDetails must be vertical'),
        ),
      );
    });
  });

  group('scrolling', () {
    testWidgets('verticalController drives the rows and is not disposed', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(_m10App(verticalController: scroll));
      expect(scroll.hasClients, isTrue);
      scroll.jumpTo(400);
      await tester.pump();
      expect(scroll.offset, 400);
      expect(dataRow(0), findsNothing);
      expect(dataRow(10), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      // Still usable: the table left it to its owner.
      expect(scroll.hasClients, isFalse);
      scroll.addListener(() {});
    });

    testWidgets('physics applies to the rows', (tester) async {
      final (v, _) = _controllers();
      await tester.pumpWidget(
        _m10App(
          verticalController: v,
          physics: const NeverScrollableScrollPhysics(),
        ),
      );
      await tester.drag(dataRow(2), const Offset(0, -200));
      await tester.pump();
      expect(v.offset, 0);
    });

    testWidgets('mountBudgetIncludesLayout reaches the row list', (
      tester,
    ) async {
      bool option() =>
          tester
              .widget<MzSliver>(find.byType(MzSliver))
              .pacing
              ?.mountBudgetIncludesLayout ??
          false;
      await tester.pumpWidget(_m10App());
      expect(option(), isFalse);
      await tester.pumpWidget(_m10App(mountBudgetIncludesLayout: true));
      expect(option(), isTrue);
      expect(dataRow(2), findsOneWidget);
    });

    testWidgets('progressiveMounting and progressiveJumps reach the row list', (
      tester,
    ) async {
      MzSliver list() => tester.widget<MzSliver>(find.byType(MzSliver));
      await tester.pumpWidget(_m10App());
      expect(list().pacing?.progressiveMounting ?? false, isFalse);
      expect(list().pacing?.progressiveJumps ?? false, isFalse);
      await tester.pumpWidget(
        _m10App(progressiveMounting: true, progressiveJumps: true),
      );
      expect(list().pacing?.progressiveMounting ?? false, isTrue);
      expect(list().pacing?.progressiveJumps ?? false, isTrue);
      expect(dataRow(2), findsOneWidget);
    });

    testWidgets('rows share one offset, also after scrolling out and in', (
      tester,
    ) async {
      final (v, h) = _controllers();
      await tester.pumpWidget(
        _m10App(verticalController: v, horizontalController: h),
      );
      // The shared offset is the body's (the row's `horizontal.body`).
      ViewportOffset row(int item) =>
          renderRow(tester, dataRow(item)).horizontal.body;
      expect(
        find.descendant(of: dataRow(2), matching: find.byType(Scrollable)),
        findsNothing,
      );
      final offset = row(2);
      expect(row(3), same(offset));
      // A row scrolled out and back in still follows the shared offset.
      h.jumpTo(100);
      await tester.pump();
      v.jumpTo(2000);
      await tester.pump();
      v.jumpTo(0);
      await tester.pump();
      expect(row(2), same(offset));
      expect(row(2).pixels, 100);
    });

    testWidgets('onScroll reports vertical scrolls only', (tester) async {
      final (_, h) = _controllers();
      final seen = <ScrollMetrics>[];
      await tester.pumpWidget(
        _m10App(horizontalController: h, onScroll: seen.add),
      );
      h.jumpTo(100);
      await tester.pump();
      expect(seen, isEmpty);
      tester
          .widget<MzTable>(find.byType(MzTable))
          .verticalDetails
          .controller!
          .jumpTo(120);
      await tester.pump();
      expect(seen, isNotEmpty);
      expect(seen.last.axis, Axis.vertical);
      expect(seen.last.pixels, 120);
    });

    testWidgets('scrollbar style and builder', (tester) async {
      const style = MzScrollbarStyle(thickness: WidgetStatePropertyAll(3));
      // The builder half (MzTableScrollbars.builder) waits for its stage.
      // Without a builder: the look's scrollbar (the plain one, as the app
      // installs no Material looks), the style on its painters.
      await tester.pumpWidget(
        _m10App(scrollbars: const MzTableScrollbars(style: style)),
      );
      expect(find.byType(Scrollbar), findsNothing);
      final painters = [
        for (final box
            in tester.allRenderObjects.whereType<RenderCustomPaint>())
          if (box.foregroundPainter case final ScrollbarPainter painter)
            painter,
      ];
      expect(painters.map((painter) => painter.thickness), [3, 3]);
    });

    // Rows never show space past their content: when the content shrinks
    // under a scroll at its end, they show its new end at once, and the
    // offset says so (the hit zones, menus and saved views read it), each
    // time it shrinks.
    testWidgets('the offset is where the rows show after the content shrinks', (
      tester,
    ) async {
      final (v, h) = _controllers();
      await tester.pumpWidget(
        _m10App(verticalController: v, horizontalController: h),
      );
      h.jumpTo(800);
      await tester.pump();
      expect(h.offset, 800);
      final hidden = <Object>{};
      for (final (hide, end) in [('c7', 650.0), ('c6', 500.0)]) {
        hidden.add(hide);
        await tester.pumpWidget(
          _m10App(
            verticalController: v,
            horizontalController: h,
            hidden: {...hidden},
          ),
        );
        // The last shown column ends at the table's end (400).
        final last = 'c${int.parse(hide.substring(1)) - 1}';
        expect(textRect(tester, headerRow(), last)!.left, closeTo(250, 16));
        expect(h.offset, end, reason: 'after hiding $hide');
        await tester.pumpAndSettle();
        expect(h.offset, end);
      }
    });

    testWidgets('the offset is where the rows show after a drag and a shrink', (
      tester,
    ) async {
      final (v, h) = _controllers();
      await tester.pumpWidget(
        _m10App(verticalController: v, horizontalController: h),
      );
      // Drag the rows near their end (no jump: the user's scroll).
      await tester.timedDrag(
        find.byType(MzTable),
        const Offset(-720, 0),
        const Duration(seconds: 2),
      );
      await tester.pumpAndSettle();
      expect(h.offset, inInclusiveRange(670, 790));
      await tester.pumpWidget(
        _m10App(verticalController: v, horizontalController: h, hidden: {'c7'}),
      );
      expect(textRect(tester, headerRow(), 'c6')!.left, closeTo(250, 16));
      expect(h.offset, 650);
    });
  });

  group('stable body', () {
    late MzTableController controller;

    setUp(() => controller = MzTableController());
    tearDown(() => controller.dispose());

    Widget host(_Settings settings) => MaterialApp(
      home: Material(
        child: SizedBox(
          width: 600,
          height: 400,
          child: MzTableTheme.merge(
            data: settings.style ?? const MzTableThemeData(),
            child: MzTable.builder(
              rowCount: _m11RowCount,
              rowKey: (i) => i,
              controller: controller,
              columns: settings.columns ?? _plain,
              columnResizing: settings.resizing
                  ? const MzColumnResizing(onResize: _ignoreResize)
                  : null,
              navigation: settings.cellNavigation
                  ? MzTableNavigation.cells(shortcuts: settings.shortcuts)
                  : settings.rowNavigation || settings.shortcuts != null
                  ? MzTableNavigation.rows(shortcuts: settings.shortcuts)
                  : null,
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                onChanged: (_) {},
                checkboxColumn: settings.checkboxColumn
                    ? const MzCheckboxColumn()
                    : null,
                cells: MzTableSelection.cells(
                  range: settings.rangeSelection,
                  columns: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    ScrollableState scrollable(WidgetTester tester) =>
        tester.state<ScrollableState>(_m11Vertical);

    double offset(WidgetTester tester) => scrollable(tester).position.pixels;

    /// The element of a data row on screen.
    Element shownRow(WidgetTester tester) => tester.element(
      find
          .byWidgetPredicate(
            (w) => w is RawMzTableRow && w.role == MzTableRowRole.data,
          )
          .at(3),
    );

    Future<void> scrollDown(WidgetTester tester) async {
      scrollable(tester).position.jumpTo(1000);
      await tester.pump();
    }

    /// Shows [from] scrolled down, then [to]: the rows keep their scroll
    /// view, offset and row state.
    Future<void> expectStable(
      WidgetTester tester,
      _Settings from,
      _Settings to,
    ) async {
      await tester.pumpWidget(host(from));
      await scrollDown(tester);
      final scroll = scrollable(tester);
      final row = shownRow(tester);
      await tester.pumpWidget(host(to));
      expect(offset(tester), 1000);
      expect(identical(scrollable(tester), scroll), isTrue, reason: 'scroll');
      expect(row.mounted, isTrue, reason: 'row state');
      // And back.
      await tester.pumpWidget(host(from));
      expect(offset(tester), 1000);
      expect(identical(scrollable(tester), scroll), isTrue, reason: 'back');
      expect(row.mounted, isTrue, reason: 'row state back');
    }

    testWidgets('a tooltip column hidden', (tester) async {
      await expectStable(
        tester,
        _Settings(columns: [_label(tooltip: (row) => 'tip $row')]),
        const _Settings(),
      );
    });

    testWidgets('the checkbox column hidden', (tester) async {
      await expectStable(
        tester,
        const _Settings(checkboxColumn: true),
        const _Settings(),
      );
    });

    testWidgets('range selection', (tester) async {
      await expectStable(
        tester,
        const _Settings(),
        const _Settings(rangeSelection: true),
      );
    });

    testWidgets('row navigation', (tester) async {
      await expectStable(
        tester,
        const _Settings(),
        const _Settings(rowNavigation: true),
      );
    });

    testWidgets('cell navigation', (tester) async {
      await expectStable(
        tester,
        const _Settings(),
        const _Settings(cellNavigation: true),
      );
    });

    testWidgets('shortcuts', (tester) async {
      await expectStable(
        tester,
        const _Settings(),
        const _Settings(
          shortcuts: {
            SingleActivator(LogicalKeyboardKey.keyJ): MzMoveIntent(
              MzTableMove.down,
            ),
          },
        ),
      );
    });

    testWidgets("the theme's row text style", (tester) async {
      await expectStable(
        tester,
        const _Settings(),
        const _Settings(
          style: MzTableThemeData(
            rowTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 13)),
          ),
        ),
      );
    });

    testWidgets("the theme's surface", (tester) async {
      await expectStable(
        tester,
        const _Settings(),
        const _Settings(
          style: MzTableThemeData(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(8)),
              side: BorderSide(),
            ),
          ),
        ),
      );
    });

    group('layers mount only while in use', () {
      final resizeLayer = find.byType(MzResizeHandles);
      final strips = find.byType(MzStripLabels);

      final resizable = <MzColumnNode>[
        _label(),
        MzColumn(
          id: 'id',
          width: const MzColumnWidth.resizable(120),
          text: (row) => '$row',
        ),
      ];
      final minimizable = <MzColumnNode>[
        _label(),
        MzColumn(
          id: 'id',
          title: 'id',
          width: const MzColumnWidth.fixed(120),
          text: (row) => '$row',
        ),
      ];

      testWidgets('a table without resizing has no resize layer', (
        tester,
      ) async {
        await tester.pumpWidget(host(const _Settings()));
        expect(resizeLayer, findsNothing);
        expect(strips, findsNothing);
        await tester.pumpWidget(
          host(_Settings(columns: resizable, resizing: true)),
        );
        expect(resizeLayer, findsOneWidget);
      });

      testWidgets('a resizable column added', (tester) async {
        await expectStable(
          tester,
          const _Settings(),
          _Settings(columns: resizable, resizing: true),
        );
      });

      testWidgets('a column the app minimizes shows its strip at once', (
        tester,
      ) async {
        await tester.pumpWidget(host(_Settings(columns: minimizable)));
        await scrollDown(tester);
        final scroll = scrollable(tester);
        final row = shownRow(tester);
        expect(strips, findsNothing);

        List<MzColumnNode> minimized({required bool value}) =>
            MzColumnMinimizeChange(const [
              'id',
            ], minimized: value).applyTo(minimizable);
        await tester.pumpWidget(
          host(_Settings(columns: minimized(value: true))),
        );
        expect(strips, findsOneWidget);
        expect(offset(tester), 1000);
        expect(identical(scrollable(tester), scroll), isTrue);
        expect(row.mounted, isTrue);

        await tester.pumpWidget(
          host(_Settings(columns: minimized(value: false))),
        );
        expect(strips, findsNothing);
        expect(row.mounted, isTrue);
      });
    });
  });

  group('surface', () {
    testWidgets('without a surface it only paints its child', (tester) async {
      await tester.pumpWidget(
        const MzTableSurface(
          surface: null,
          textDirection: TextDirection.ltr,
          child: SizedBox(width: 10, height: 10),
        ),
      );
      expect(find.byType(MzTableSurface), paintsNothing);
      expect(find.byType(SizedBox), findsOneWidget);
    });

    testWidgets('adding or dropping the surface keeps the child', (
      tester,
    ) async {
      const key = GlobalObjectKey('child');
      Widget surface(ShapeDecoration? surface) => MzTableSurface(
        surface: surface,
        textDirection: TextDirection.ltr,
        child: const SizedBox(key: key, width: 10, height: 10),
      );
      await tester.pumpWidget(surface(null));
      final element = tester.element(find.byKey(key));
      await tester.pumpWidget(
        surface(
          const ShapeDecoration(
            color: Color(0xFF00FF00),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(4)),
            ),
          ),
        ),
      );
      expect(tester.element(find.byKey(key)), same(element));
      await tester.pumpWidget(surface(null));
      expect(tester.element(find.byKey(key)), same(element));
    });

    testWidgets('a rounded surface clips its child to the shape', (
      tester,
    ) async {
      await tester.pumpWidget(
        const Center(
          child: SizedBox(
            width: 100,
            height: 100,
            child: MzTableSurface(
              surface: ShapeDecoration(
                color: Color(0xFF00FF00),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(20)),
                ),
              ),
              textDirection: TextDirection.ltr,
              child: ColoredBox(color: Color(0xFFFF0000)),
            ),
          ),
        ),
      );
      expect(
        find.byType(MzTableSurface),
        paints
          ..rrect(color: const Color(0xFF00FF00))
          ..clipPath()
          ..rect(color: const Color(0xFFFF0000)),
      );
    });

    testWidgets('the box table sits on the theme surface', (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: MzTableSurface(
            surface: ShapeDecoration(color: Color(0xFF0000FF), shape: Border()),
            textDirection: TextDirection.ltr,
            child: SizedBox.expand(),
          ),
        ),
      );
      expect(
        find.byType(MzTableSurface),
        paints..rect(color: const Color(0xFF0000FF)),
      );
    });
  });

  group('widgets app', () {
    testWidgets('a filter row box takes text and reports it without Material', (
      tester,
    ) async {
      final filters = <MzColumnFilterInput>[];
      await _m13Pump(
        tester,
        MzTable.builder(
          rowCount: people.length,
          rowKey: (i) => people[i].id,
          columns: personColumns(),
          filtering: MzTableFiltering(
            onChanged: (change) => filters.add(change.input),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final boxes = find.byType(EditableText);
      expect(boxes, findsNWidgets(3));
      await tester.enterText(boxes.at(1), 'Os');
      await tester.pump(kMzFilterTypingDelay);
      expect(filters.single.columnId, 'city');
      expect(filters.single.text, 'Os');
    });

    testWidgets('a group panel shows its chips without Material', (
      tester,
    ) async {
      final grouped = ValueNotifier<List<Object>>(const []);
      addTearDown(grouped.dispose);
      await _m13Pump(
        tester,
        ValueListenableBuilder(
          valueListenable: grouped,
          builder: (context, value, _) {
            final grouping = MzTableGrouping(
              groupedColumns: value,
              onGroupingChanged: (change) => grouped.value = change.columnIds,
            );
            return Column(
              children: [
                MzTableGroupPanel(columns: personColumns(), grouping: grouping),
                Expanded(
                  child: MzTable.builder(
                    rowCount: people.length,
                    rowKey: (i) => people[i].id,
                    columns: personColumns(),
                    grouping: grouping,
                  ),
                ),
              ],
            );
          },
        ),
      );
      grouped.value = const ['city'];
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(MzGroupChip), findsOneWidget);
      // The plain chip's remove button.
      await tester.tap(
        find
            .descendant(
              of: find.byType(MzGroupChip),
              matching: find.byType(GestureDetector),
            )
            .last,
      );
      await tester.pump();
      expect(grouped.value, isEmpty);
    });

    testWidgets(
      'defaultShortcuts, defaultShortcutsFor, shrinkWrap toggle, and dispose '
      'safety (#101)',
      (tester) async {
        expect(MzTable.defaultShortcuts, isNotEmpty);
        expect(MzTable.defaultShortcutsFor(TargetPlatform.macOS), isNotEmpty);
        var shrink = false;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    width: 400,
                    height: 250,
                    child: MzTable.builder(
                      rowCount: 3,
                      shrinkWrap: shrink,
                      columns: [
                        MzColumn(
                          id: 'a',
                          width: const MzColumnWidth.fixed(120),
                          text: (i) => 'r$i',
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
        rebuild(() => shrink = true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '_RenderMzTableBounds dryLayout, shrinkWrap, and pinned bottom group',
      (tester) async {
        await pumpTable(
          tester,
          SizedBox(
            width: 360,
            height: 260,
            child: MzTable(
              delegate: MzTableBuilderDelegate(
                rowCount: 3,
                rowKey: (i) => i,
                rowKindAt: (i) => i == 2
                    ? const MzTableRowKind.group(level: 0)
                    : MzTableRowKind.row,
                groupAt: (i) => i == 2
                    ? const MzTableGroup(
                        key: 'g2',
                        columnId: 'a',
                        value: 'BottomGroup',
                        depth: 0,
                        count: 1,
                        collapsed: false,
                      )
                    : null,
              ),
              grouping: const MzTableGrouping(pinned: false),
              pinning: MzTablePinning(
                rowPin: (i) => i == 2 ? const MzRowPin.trailing() : null,
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  title: 'A',
                  width: const MzColumnWidth.fixed(160),
                  text: (i) => 'a$i',
                ),
              ],
            ),
          ),
        );
        RenderBox? boundsBox;
        void walk(RenderObject o) {
          if (o.runtimeType.toString() == '_RenderMzTableBounds') {
            boundsBox = o as RenderBox;
            return;
          }
          o.visitChildren(walk);
        }

        walk(tester.renderObject(find.byType(MzTable)));
        expect(boundsBox, isNotNull);
        expect(
          boundsBox!.getDryLayout(
            const BoxConstraints(maxWidth: 360, maxHeight: 260),
          ),
          isNot(Size.zero),
        );
        expect(boundsBox!.getDryLayout(const BoxConstraints()), Size.zero);
        expect(
          MzTableBuilderDelegate(rowCount: 1, rowKey: (i) => i).groupEndOf(0),
          isNull,
        );
      },
    );

    testWidgets(
      'directData widget cell updates DefaultTextStyle on selection/focus '
      'restyle and addRepaintBoundaries toggle cleans up layer safely',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var boundaries = true;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                controller: ctrl,
                rowCount: 2,
                rowKey: (i) => i,
                selection: const MzTableSelection.cells(),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(140),
                    addRepaintBoundaries: boundaries,
                    cellStyle: MzCellStyle(
                      textStyle: WidgetStateProperty.resolveWith(
                        (s) => s.contains(WidgetState.selected)
                            ? const TextStyle(color: Color(0xFFCC0000))
                            : null,
                      ),
                    ),
                    cellBuilder: (context, cell) => Text(
                      'cell ${cell.row}',
                      key: ValueKey('cell-${cell.row}'),
                    ),
                  ),
                ],
              );
            },
          ),
        );
        // Select cell (0, 'a') to trigger restyleCells on the directData cell.
        ctrl.range.startRange(0, 'a');
        await tester.pump();
        final selectedStyle = DefaultTextStyle.of(
          tester.element(find.byKey(const ValueKey('cell-0'))),
        ).style;
        expect(selectedStyle.color, const Color(0xFFCC0000));

        // Toggle addRepaintBoundaries true -> false -> true without error.
        rebuild(() => boundaries = false);
        await tester.pump();
        rebuild(() => boundaries = true);
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'horizontal scroll physics updates on platform change, itemExtent '
      'tracks rowDetails expanded toggle, and dragged blendMode + '
      'MzRowDecorationInset dependency work cleanly',
      (tester) async {
        var platform = TargetPlatform.iOS;
        var expanded = <Object>{};
        late StateSetter rebuild;
        final h = ScrollController();
        addTearDown(h.dispose);
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MaterialApp(
                theme: ThemeData(platform: platform),
                home: Scaffold(
                  body: SizedBox(
                    width: 300,
                    height: 300,
                    child: MzTableTheme(
                      data: MzTableThemeData(
                        rowDecoration: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.dragged)
                              ? const MzRowDecoration(
                                  blendMode: BlendMode.srcOver,
                                )
                              : null,
                        ),
                      ),
                      child: MzTable.builder(
                        rowCount: 4,
                        rowKey: (i) => i,
                        itemExtent: 40,
                        horizontalDetails: ScrollableDetails.horizontal(
                          controller: h,
                        ),
                        columns: [
                          for (var c = 0; c < 4; c++)
                            MzColumn(
                              id: 'c$c',
                              title: 'C$c',
                              width: const MzColumnWidth.fixed(120),
                              text: (i) => 'r$i c$c',
                            ),
                        ],
                        rowDetails: MzRowDetails(
                          expanded: expanded,
                          builder: (_, row) =>
                              SizedBox(height: 60, child: Text('detail $row')),
                        ),
                        rowReordering: MzRowReordering(onReorder: (_) {}),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
        expect(h.position.physics, isA<BouncingScrollPhysics>());
        rebuild(() => platform = TargetPlatform.android);
        await tester.pumpAndSettle();
        expect(h.position.physics, isA<ClampingScrollPhysics>());

        // Toggle rowDetails.expanded empty -> non-empty with itemExtent set.
        rebuild(() => expanded = {0});
        await tester.pumpAndSettle();
        expect(find.text('detail 0'), findsOneWidget);

        // Dragging a row with MzRowDecoration(blendMode: ...) and no color/
        // gradient renders dragged feedback without BoxDecoration assert.
        final rowCenter = cellRect(tester, dataRow(1), 'c0')!.center;
        final g = await tester.startGesture(
          rowCenter,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 50));
        await g.moveBy(const Offset(0, 45));
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // MzRowDecorationInset.maybeOf registers a dependency so a const child
        // rebuilds when inset updates.
        var inset = const EdgeInsets.symmetric(horizontal: 4);
        late StateSetter rebuildInset;
        EdgeInsets? seenInset;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              rebuildInset = setState;
              return MzRowDecorationInset(
                inset: inset,
                child: Builder(
                  builder: (ctx) {
                    seenInset = MzRowDecorationInset.maybeOf(ctx)?.inset;
                    return const SizedBox.shrink();
                  },
                ),
              );
            },
          ),
        );
        expect(seenInset, const EdgeInsets.symmetric(horizontal: 4));
        rebuildInset(() => inset = const EdgeInsets.symmetric(horizontal: 12));
        await tester.pump();
        expect(seenInset, const EdgeInsets.symmetric(horizontal: 12));
      },
    );

    testWidgets(
      'pinned bottom height accounts for trailing group rows, _NoSurface '
      'hitTest returns false, and _RenderMzTableBounds exposes shrinkWrap',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 300,
                child: MzTable(
                  shrinkWrap: true,
                  pinning: const MzTablePinning(trailingRowCount: 1),
                  columns: [
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'r$i',
                    ),
                  ],
                  grouping: const MzTableGrouping(pinned: false),
                  delegate: MzTableBuilderDelegate(
                    rowCount: 2,
                    rowKey: (i) => i,
                    rowKindAt: (i) => i == 1
                        ? const MzTableRowKind.group(level: 0)
                        : MzTableRowKind.row,
                    groupAt: (i) => i == 1
                        ? const MzTableGroup(
                            key: 'g1',
                            columnId: 'a',
                            value: 'Group',
                            depth: 0,
                            count: 0,
                            collapsed: false,
                          )
                        : null,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final bounds = tester.allRenderObjects.firstWhere(
          (r) => r.runtimeType.toString() == '_RenderMzTableBounds',
        );
        expect((bounds as dynamic).shrinkWrap, isTrue);
        final noSurface = tester
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .map((w) => w.decoration)
            .firstWhere((d) => d.runtimeType.toString() == '_NoSurface');
        expect(noSurface.hitTest(const Size(100, 100), Offset.zero), isFalse);
      },
    );
  });
}

String _name(int i) => 'Name $i';
String _city(int i) => 'City ${i % 7}';

final _columns = <MzColumnNode>[
  const MzColumn(
    id: 'id',
    title: 'Id',
    width: MzColumnWidth.fixed(80),
    pin: MzColumnPin.leading,
    rowNumberStart: 1,
  ),
  const MzColumn(
    id: 'name',
    title: 'Name',
    width: MzColumnWidth.fixed(200),
    text: _name,
  ),
  for (var c = 0; c < 8; c++)
    MzColumn(
      id: 'c$c',
      title: 'Col $c',
      width: const MzColumnWidth.fixed(150),
      text: _city,
    ),
];

Widget _app(Widget table) => MaterialApp(home: Scaffold(body: table));

// --- Helpers from mz_table_body_rows_layout_test.dart ---
typedef _R = ({int id, String name, bool tall});

final List<_R> _rows = [
  for (var i = 0; i < 6; i++) (id: i, name: 'row $i', tall: i == 1),
];

final _m1Columns = <MzColumnNode>[
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(200),
    cellBuilder: (_, cell) => Text(_rows[cell.row].name),
  ),
];

Future<void> _pump(WidgetTester tester, Widget table) => tester.pumpWidget(
  MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 300, height: 600, child: table),
      ),
    ),
  ),
);

// --- Helpers from mz_table_box_test.dart ---
class _Row {
  const _Row(this.id, this.name);
  final int id;
  final String name;
}

List<MzColumnNode> _m2Columns(List<_Row> rows, {bool nameHidden = false}) => [
  MzColumn(
    id: 'id',
    width: const MzColumnWidth.fixed(80),
    pin: MzColumnPin.leading,
    headerBuilder: (_) => const Text('ID'),
    cellBuilder: (_, cell) => Text('id-${rows[cell.row].id}'),
  ),
  MzColumn(
    id: 'name',
    hidden: nameHidden,
    headerBuilder: (_) => const Text('Name'),
    cellBuilder: (_, cell) => Text(rows[cell.row].name),
  ),
];

MzTableDelegate _data(List<_Row> rows) => MzTableBuilderDelegate(
  rowCount: rows.length,
  rowKey: (i) => rows[i].id,
  indexOfRowKey: (key) => rows.indexWhere((r) => r.id == key),
);

MzTableThemeData _style(double rowHeight) =>
    MzTableThemeData(dataRowHeight: rowHeight);

List<_Row> _m2Rows(int n) => [for (var i = 0; i < n; i++) _Row(i, 'row $i')];

Widget _host(Widget table) => MaterialApp(
  home: Scaffold(body: SizedBox(width: 600, height: 400, child: table)),
);

ScrollPosition _vertical(WidgetTester tester) => tester
    .stateList<ScrollableState>(find.byType(Scrollable))
    .map((state) => state.position)
    .firstWhere((position) => position.axis == Axis.vertical);

// --- Helpers from mz_table_configure_test.dart ---
const _rowCount = 3;
const _width = 400.0;

MzColumn _m3Name({String title = 'Name'}) => MzColumn(
  id: 'name',
  title: title,
  width: const MzColumnWidth.fixed(120),
  text: (i) => 'row $i',
);

MzColumn _qty({double initial = 80, bool hidden = false}) => MzColumn(
  id: 'qty',
  title: 'Qty',
  width: MzColumnWidth.resizable(initial),
  hidden: hidden,
  text: (i) => '$i',
);

Widget _m3App(Widget child) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: _width, height: 300, child: child),
    ),
  ),
);

Widget _table({required bool sliver, required List<MzColumnNode> columns}) =>
    sliver
    ? CustomScrollView(
        slivers: [
          MzSliverTable.builder(
            rowCount: _rowCount,
            rowKey: (i) => i,
            columns: columns,
          ),
        ],
      )
    : MzTable.builder(rowCount: _rowCount, rowKey: (i) => i, columns: columns);

/// The header's painted titles.
List<Object?> _titles(WidgetTester tester) =>
    renderRow(tester, headerRow()).debugCellTexts.values.toList();

List<Object> _leaves(WidgetTester tester) => [
  for (final column in planOf(tester).leaves) column.id,
];

// --- Helpers from mz_table_constraints_test.dart ---
String _number(int i) => '${i + 1}';

const _m4Columns = <MzColumnNode>[
  MzColumn(id: 'n', width: MzColumnWidth.fixed(120), text: _number),
];

Widget _m4Table() => MzTable.builder(rowCount: 3, columns: _m4Columns);

/// The errors reported while [tester] pumped, after taking them.
List<Object> _errors(WidgetTester tester) {
  final errors = <Object>[];
  for (Object? error; (error = tester.takeException()) != null;) {
    errors.add(error!);
  }
  return errors;
}

Future<void> _m4Pump(WidgetTester tester, Widget child) async {
  final reported = <FlutterErrorDetails>[];
  final previous = FlutterError.onError;
  FlutterError.onError = reported.add;
  try {
    await tester.pumpWidget(MaterialApp(home: Material(child: child)));
  } finally {
    FlutterError.onError = previous;
  }
  _errors(tester);
  _reported = reported;
}

List<FlutterErrorDetails> _reported = const [];

// --- Helpers from mz_table_empty_test.dart ---
String _id(int i) => 'id-$i';

const _m5Columns = <MzColumnNode>[MzColumn(id: 'id', title: 'ID', text: _id)];

Widget _sized(double height, Widget table) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: height, child: table),
    ),
  ),
);

MzTable _m5Table(List<int> rows, WidgetBuilder? empty) => MzTable.builder(
  rowCount: rows.length,
  rowKey: (i) => rows[i],
  columns: _m5Columns,
  itemExtent: 40,
  emptyBuilder: empty,
);

const _names = ['Ann', 'Bo'];

String _m5Name(int i) => _names[i];

const _rowColumns = <MzColumnNode>[
  MzColumn(id: 'name', width: MzColumnWidth.fixed(120), text: _m5Name),
];

Widget? _foot(BuildContext context, MzColumn column) => const Text('foot');

Future<void> withSemantics(
  WidgetTester tester,
  Future<void> Function() body,
) async {
  final handle = tester.ensureSemantics();
  try {
    await body();
  } finally {
    handle.dispose();
  }
}

// --- Helpers from mz_table_foreground_test.dart ---
const _key = ValueKey('foreground');

Widget _m6Table({
  bool header = true,
  bool pinned = true,
  int lead = 0,
  ScrollController? vertical,
  VoidCallback? onTap,
}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      height: 300,
      child: MzTable.builder(
        rowCount: 30,
        rowKey: (r) => r,
        itemExtent: 30,
        header: header ? MzTableHeader(height: 40, pinned: pinned) : null,
        pinning: MzTablePinning(leadingRowCount: lead),
        verticalDetails: ScrollableDetails.vertical(controller: vertical),
        columns: [
          MzColumn(
            id: 'a',
            width: const MzColumnWidth.fixed(100),
            text: (r) => '$r',
          ),
        ],
        foregroundBuilder: (_) => SizedBox.expand(
          key: _key,
          child: Align(
            alignment: Alignment.topLeft,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: const SizedBox(width: 20, height: 20),
            ),
          ),
        ),
      ),
    ),
  ),
);

// --- Helpers from mz_table_heights_test.dart ---
final _items = [for (var i = 0; i < 20; i++) i];

final _m7Columns = <MzColumnNode>[
  MzColumn(
    id: 'value',
    width: const MzColumnWidth.fixed(150),
    drivesHeight: true,
    cellBuilder: (_, cell) =>
        SizedBox(height: 70, child: Text('row ${_items[cell.row]}')),
  ),
];

double _rowExtent(int index) => 50;

// --- Helpers from mz_table_opt_in_test.dart ---
final _m8Columns = [
  for (final id in ['a', 'b', 'c'])
    MzColumn(
      id: id,
      title: 'Column $id',
      width: const MzColumnWidth.fixed(100),
      text: (i) => '$id$i',
    ),
];

/// The ids the header shows, left to right.
List<Object> _shown(WidgetTester tester) {
  final solution = solutionOf(tester);
  return [...solution.widthById.keys]..sort(
    (a, b) =>
        solution.shownSpanOf(a)!.$1.compareTo(solution.shownSpanOf(b)!.$1),
  );
}

Widget _m8Table({MzColumnMenu? menu, MzColumnReordering? reordering}) =>
    MzTable.builder(
      rowCount: 20,
      columns: _m8Columns,
      itemExtent: 30,
      columnMenu: menu,
      sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
      columnReordering: reordering,
    );

Future<void> _drag(WidgetTester tester, Offset from, Offset by) async {
  final g = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await g.moveBy(by / 2);
  await tester.pump();
  await g.moveBy(by / 2);
  await tester.pump();
  await g.up();
  await tester.pumpAndSettle();
}

// --- Helpers from mz_table_scroll_view_test.dart ---
String _m9Id(int i) => 'id-${i + 1}';

const _m9Columns = <MzColumnNode>[MzColumn(id: 'id', title: 'ID', text: _m9Id)];

Widget _m9App(Widget table) => MaterialApp(
  home: Scaffold(body: SizedBox(width: 400, height: 300, child: table)),
);

class _Behavior extends MaterialScrollBehavior {
  const _Behavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {PointerDeviceKind.mouse};
}

// --- Helpers from mz_table_scrolling_test.dart ---
String _text(int c, int i) => 'c$c-$i';

List<MzColumnNode> _m10Columns({Set<Object> hidden = const {}}) => [
  for (var c = 0; c < 8; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(150),
      text: (i) => _text(c, i),
      hidden: hidden.contains('c$c'),
    ),
];

Widget _m10App({
  ScrollController? verticalController,
  ScrollController? horizontalController,
  ScrollPhysics? physics,
  ValueChanged<ScrollMetrics>? onScroll,
  MzTableScrollbars? scrollbars,
  bool mountBudgetIncludesLayout = false,
  bool progressiveMounting = false,
  bool progressiveJumps = false,
  Set<Object> hidden = const {},
}) => _OnScroll(
  controller: verticalController,
  onScroll: onScroll,
  builder: (verticalController) => MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 240,
          child: MzTableTheme.merge(
            data: MzTableThemeData(
              dataRowHeight: 40,
              headerTheme: const MzTableRowThemeData(height: 40),
              scrollbars: scrollbars,
            ),
            child: MzTable.builder(
              rowCount: 100,
              rowKey: (i) => i,
              // The app's columns, [hidden] hidden.
              columns: _m10Columns(hidden: hidden),
              verticalDetails: ScrollableDetails.vertical(
                controller: verticalController,
                physics: physics,
              ),
              horizontalDetails: ScrollableDetails.horizontal(
                controller: horizontalController,
              ),
              performance: MzTablePerformance(
                pacing: MzMountPacing(
                  mountBudgetIncludesLayout: mountBudgetIncludesLayout,
                  progressiveMounting: progressiveMounting,
                  progressiveJumps: progressiveJumps,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

/// The old onScroll: the metrics of the rows' vertical scroll as it
/// moves, read from its controller (the given one, else one of its own).
class _OnScroll extends StatefulWidget {
  const _OnScroll({
    required this.controller,
    required this.onScroll,
    required this.builder,
  });

  final ScrollController? controller;
  final ValueChanged<ScrollMetrics>? onScroll;
  final Widget Function(ScrollController? controller) builder;

  @override
  State<_OnScroll> createState() => _OnScrollState();
}

class _OnScrollState extends State<_OnScroll> {
  ScrollController? _own;

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  void _scrolled() {
    final controller = widget.controller ?? _own!;
    widget.onScroll?.call(controller.position);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onScroll == null) return widget.builder(widget.controller);
    final controller =
        widget.controller ??
        (_own ??= ScrollController()..addListener(_scrolled));
    return widget.builder(controller);
  }
}

/// The table's two scroll controllers (the legacy `tableView` reads).
(ScrollController, ScrollController) _controllers() {
  final v = ScrollController();
  final h = ScrollController();
  addTearDown(v.dispose);
  addTearDown(h.dispose);
  return (v, h);
}

// --- Helpers from mz_table_stable_body_test.dart ---
const _m11RowCount = 200;

MzColumn _label({String? Function(int row)? tooltip}) => MzColumn(
  id: 'label',
  width: const MzColumnWidth.fixed(160),
  text: (row) => 'row $row',
  tooltip: tooltip,
);

final _plain = <MzColumnNode>[_label()];

/// The rows' scroll view (the rows themselves scroll sideways).
final _m11Vertical = find.byWidgetPredicate(
  (widget) =>
      widget is Scrollable && widget.axisDirection == AxisDirection.down,
);

/// The app ignoring resizes (the grabs show with a callback).
void _ignoreResize(MzColumnResizeEvent event) {}

class _Settings {
  const _Settings({
    this.columns,
    this.checkboxColumn = false,
    this.resizing = false,
    this.rangeSelection = false,
    this.rowNavigation = false,
    this.cellNavigation = false,
    this.shortcuts,
    this.style,
  });

  final List<MzColumnNode>? columns;
  final bool checkboxColumn;

  /// Resize grabs (columnResizing, with resizable columns).
  final bool resizing;
  final bool rangeSelection;
  final bool rowNavigation;
  final bool cellNavigation;
  final Map<ShortcutActivator, Intent>? shortcuts;
  final MzTableThemeData? style;
}

// --- Helpers from mz_table_widgets_app_test.dart ---
Future<void> _m13Pump(WidgetTester tester, Widget table) async {
  tester.view
    ..physicalSize = const Size(600, 400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xFF2196F3),
      pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
        settings: settings,
        pageBuilder: (context, _, _) => builder(context),
      ),
      home: MzTableTheme(
        data: const MzTableThemeData(dataRowHeight: 30),
        child: table,
      ),
    ),
  );
}
