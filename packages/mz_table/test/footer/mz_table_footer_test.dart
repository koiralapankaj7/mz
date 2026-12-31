import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/fuzz_seeds.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_table_footer
  _run1(); // mz_table_footer_row
  _run2(); // mz_table_footer_table
  _run3(); // where the label of the totals goes
}

// ---- footer/mz_table_footer_test.dart ----
int _one(int i) => 1;

const _columns = <MzColumnNode>[
  MzColumn(id: 'name', title: 'Name', text: nameOf),
  MzColumn(id: 'city', title: 'City', text: cityOf),
  MzColumn(id: 'n', title: 'N', value: _one, aggregate: MzAggregate.sum),
];

void _run0() {
  test('totals: aggregates formatted, the label in the first column', () {
    final plan = MzColumnPlan(_columns);
    const footer = MzTableFooter.totals(totals: {'n': 12});
    expect(footer.textOf(plan, plan.leaves[0], 600), 'Total');
    expect(footer.textOf(plan, plan.leaves[1], 600), isNull);
    expect(footer.textOf(plan, plan.leaves[2], 600), '12');
  });

  test('totals: a label of its own in the column asked', () {
    final plan = MzColumnPlan(_columns);
    const footer = MzTableFooter.totals(
      totals: {},
      label: 'Sum',
      labelColumn: 'city',
    );
    expect(footer.textOf(plan, plan.leaves[0], 600), isNull);
    expect(footer.textOf(plan, plan.leaves[1], 600), 'Sum');
  });

  testWidgets('the label goes in the first column the row shows, a '
      'leading pin declared later', (tester) async {
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 3,
        columns: const [
          MzColumn(id: 'name', title: 'Name', text: nameOf),
          MzColumn(
            id: 'city',
            title: 'City',
            text: cityOf,
            pin: MzColumnPin.leading,
          ),
          MzColumn(
            id: 'n',
            title: 'N',
            value: _one,
            aggregate: MzAggregate.sum,
          ),
        ],
        footer: const MzTableFooter.totals(totals: {'n': 3}),
      ),
    );
    final footer = rowsOf(tester, role: MzTableRowRole.footer).single;
    expect(footer.debugCellTexts, {'city': 'Total', 'n': '3'});
  });

  // Contract A5: settings never compare the app's maps; the table's build
  // reads the totals again (the footer row compares the texts it paints).
  test('equal by value; the totals map is not compared', () {
    const totals = <Object, Object?>{};
    expect(
      const MzTableFooter.totals(totals: totals, height: 3),
      const MzTableFooter.totals(totals: totals, height: 3),
    );
    expect(
      const MzTableFooter.totals(totals: totals),
      MzTableFooter.totals(totals: Map.of(totals)),
    );
    expect(
      const MzTableFooter.totals(totals: totals, height: 3),
      isNot(const MzTableFooter.totals(totals: totals)),
    );
  });

  testWidgets('a footer row pinned at the bottom', (tester) async {
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 100,
        columns: _columns,
        footer: const MzTableFooter.totals(totals: {'n': 100}, height: 40),
      ),
    );
    final footer = rowsOf(tester, role: MzTableRowRole.footer).single;
    expect(footer.size.height, 40);
    expect(footer.localToGlobal(Offset.zero).dy, 600 - 40);
    expect(footer.debugCellTexts, {'name': 'Total', 'n': '100'});
  });

  testWidgets("the app's cells", (tester) async {
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 1,
        columns: _columns,
        footer: MzTableFooter(
          cellBuilder: (context, column) => Text('F ${column.id}'),
        ),
      ),
    );
    expect(find.text('F name'), findsOneWidget);
    expect(find.text('F n'), findsOneWidget);
  });
}

// ---- footer/mz_table_footer_test.dart ----
// The footer row lays a cell under each shown column, from its cell
// builder (an empty cell where it builds none), as tall as the theme's
// footer height unless given one, in the footer theme's text style (the
// legacy test/legacy/footer/mz_table_footer_test.dart; the footer row
// is the table's footer slot now, MzTableFooterRow and its MzCellRowSync
// are gone, D6).

MzColumn _col(String id) =>
    MzColumn(id: id, width: const MzColumnWidth.fixed(100));

Future<List<Object>> _pump(
  WidgetTester tester, {
  double? height,
  MzTableThemeData theme = const MzTableThemeData(),
}) async {
  final asked = <Object>[];
  await pumpApp(
    tester,
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: 200,
        child: MzTableTheme(
          data: theme,
          child: MzTable.builder(
            rowCount: 0,
            columns: [_col('a'), _col('b'), _col('c')],
            footer: MzTableFooter(
              height: height,
              cellBuilder: (context, column) {
                asked.add(column.id);
                return column.id == 'b' ? null : Text('sum ${column.id}');
              },
            ),
          ),
        ),
      ),
    ),
  );
  return asked;
}

void _run1() {
  testWidgets('each shown column gets its cell, empty where none is built', (
    tester,
  ) async {
    final asked = await _pump(tester);
    expect(asked, ['a', 'b', 'c']);
    expect(find.text('sum a'), findsOneWidget);
    expect(find.text('sum c'), findsOneWidget);
    expect(tester.getTopLeft(find.text('sum c')).dx, greaterThanOrEqualTo(200));
  });

  testWidgets('the row is as tall as the footer theme says', (tester) async {
    await _pump(
      tester,
      theme: const MzTableThemeData(
        footerTheme: MzTableRowThemeData(height: 30),
      ),
    );
    expect(tester.getSize(footerRow()).height, 30);
    // Its own height wins.
    await _pump(
      tester,
      height: 52,
      theme: const MzTableThemeData(
        footerTheme: MzTableRowThemeData(height: 30),
      ),
    );
    expect(tester.getSize(footerRow()).height, 52);
  });

  testWidgets('the cells take the footer text style', (tester) async {
    const color = Color(0xff123456);
    await _pump(
      tester,
      theme: const MzTableThemeData(
        footerTheme: MzTableRowThemeData(textStyle: TextStyle(color: color)),
      ),
    );
    final text = tester.widget<RichText>(
      find.descendant(of: find.text('sum a'), matching: find.byType(RichText)),
    );
    expect(text.text.style?.color, color);
  });
}

// ---- footer/mz_table_footer_test.dart ----
// MzTableFooter on the table: a row of the app's cells pinned at the
// bottom, one per shown column, that follows the columns' widths, order and
// sideways scroll, with its own height and the app's own cells (the legacy
// test/legacy/footer/mz_table_footer_test.dart). Rows are read by index.

Widget? _cell(BuildContext context, MzColumn column) =>
    column.id == 'age' ? null : Text('sum ${column.id}');

Widget _table({
  MzTableFooter? footer = const MzTableFooter(cellBuilder: _cell),
  List<Person> rows = people,
  List<MzColumnNode>? columns,
  ScrollController? side,
}) => MzTable(
  // The legacy MzTable.list: keyed rows whose revision is their item.
  delegate: MzTableBuilderDelegate(
    rowCount: rows.length,
    rowKey: (i) => rows[i].id,
    indexOfRowKey: (key) => rows.indexWhere((p) => p.id == key),
  ),
  columns: columns ?? personColumns(rows: rows),
  horizontalDetails: ScrollableDetails.horizontal(controller: side),
  footer: footer,
);

void _run2() {
  testWidgets('without footer there is no footer row', (tester) async {
    await pumpTable(tester, _table(footer: null));
    expect(footerRow(), findsNothing);
  });

  testWidgets('a cell per column, under the columns, pinned at the bottom', (
    tester,
  ) async {
    final many = [
      for (var i = 0; i < 60; i++) Person(100 + i, 'P$i', 'Oslo', i),
    ];
    await pumpTable(tester, _table(rows: many));
    expect(find.text('sum name'), findsOneWidget);
    expect(find.text('sum city'), findsOneWidget);
    expect(find.text('sum age'), findsNothing);
    expect(tester.getTopLeft(find.text('sum city')).dx, closeTo(100, 8));
    final footer = tester.getRect(footerRow());
    expect(footer.bottom, closeTo(400, 0.5));
    // Rows scroll under it; it stays.
    await tester.drag(dataRow(0), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getRect(footerRow()).top, footer.top);
  });

  testWidgets('height sets the footer height', (tester) async {
    await pumpTable(
      tester,
      _table(footer: const MzTableFooter(cellBuilder: _cell, height: 48)),
    );
    expect(tester.getSize(footerRow()).height, 48);
  });

  testWidgets('the footer follows column order and sideways scroll', (
    tester,
  ) async {
    var hidden = <Object>{};
    final side = ScrollController();
    addTearDown(side.dispose);
    List<MzColumnNode> wide() => [
      for (var i = 0; i < 8; i++)
        MzColumn(
          id: 'c$i',
          title: 'C$i',
          width: const MzColumnWidth.fixed(150),
          hidden: hidden.contains('c$i'),
          text: (r) => personText('c$i', people[r]),
        ),
    ];
    await pumpTable(
      tester,
      Host(
        builder: (context, host) => _table(columns: wide(), side: side),
      ),
      size: const Size(400, 300),
    );
    final before = tester.getTopLeft(find.text('sum c0')).dx;
    final header = headerLeft(tester, 'C0');
    await tester.drag(dataRow(0), const Offset(-200, 0));
    await tester.pumpAndSettle();
    final moved = header - headerLeft(tester, 'C0');
    expect(moved, greaterThan(0));
    expect(before - tester.getTopLeft(find.text('sum c0')).dx, moved);

    // A column the app hides takes its footer cell along.
    tester.state<HostState>(find.byType(Host)).update(() => hidden = {'c0'});
    await tester.pumpAndSettle();
    expect(find.text('sum c0'), findsNothing);
  });

  group('totals', () {
    List<MzColumnNode> columns(Map<int, int> builds) => [
      personColumn('name'),
      MzColumn(
        id: 'age',
        title: 'Age',
        width: const MzColumnWidth.fixed(100),
        aggregate: MzAggregate.sum,
        format: (value) => 'Σ $value',
        numeric: true,
        cellBuilder: (context, cell) {
          final person = people[cell.row];
          builds[person.id] = (builds[person.id] ?? 0) + 1;
          return Text('${person.age}');
        },
      ),
      personColumn('city'),
    ];

    testWidgets('each aggregate column shows its total, the first data '
        'column the label; new totals show in the footer', (tester) async {
      final semantics = tester.ensureSemantics();
      final builds = <int, int>{};
      final cols = columns(builds);
      Widget table(Map<Object, Object?> totals) => _table(
        columns: cols,
        footer: MzTableFooter.totals(totals: totals),
      );
      await pumpTable(tester, table(const {'age': 167}));
      final footer = renderRow(tester, footerRow());
      expect(footer.debugCellTexts['name'], 'Total');
      expect(textRect(tester, footerRow(), 'name')!.left, closeTo(8, 0.5));
      expect(footer.debugCellTexts['age'], 'Σ 167');
      // Aligned like the column's cells: at its end.
      expect(textRect(tester, footerRow(), 'age')!.right, closeTo(192, 0.5));
      expect(
        find.semantics.byLabel('Σ 167').evaluate().single,
        matchesSemantics(label: 'Σ 167', hint: 'Age'),
      );

      builds.clear();
      await pumpTable(tester, table(const {'age': 200}));
      expect(renderRow(tester, footerRow()).debugCellTexts['age'], 'Σ 200');
      // Contract A5: the table's build updates every row on screen, so
      // each widget cell on screen builds once again (as ListView.builder
      // builds its visible children), never more.
      expect(builds.values, everyElement(1));
      semantics.dispose();
    });

    testWidgets('label and labelColumn place the label', (tester) async {
      await pumpTable(
        tester,
        _table(
          columns: columns({}),
          footer: const MzTableFooter.totals(
            totals: {'age': 3},
            label: 'Sum',
            labelColumn: 'city',
          ),
        ),
      );
      final footer = renderRow(tester, footerRow());
      expect(footer.debugCellTexts.values, isNot(contains('Total')));
      expect(footer.debugCellTexts['city'], 'Sum');
      expect(textRect(tester, footerRow(), 'city')!.left, closeTo(208, 0.5));
      expect(footer.debugCellTexts['age'], 'Σ 3');
    });
  });

  test('MzTableFooter compares its settings', () {
    const a = MzTableFooter(cellBuilder: _cell);
    const b = MzTableFooter(cellBuilder: _cell);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(const MzTableFooter(cellBuilder: _cell, height: 4), isNot(a));
    const t = MzTableFooter.totals(
      totals: {'n': 1},
      label: 'Sum',
      labelColumn: 'name',
      height: 40,
      decoration: MzRowDecoration(color: Color(0xff112233)),
    );
    expect(t.hashCode, t.hashCode);
    expect(t.toString(), contains('label: "Sum"'));
    expect(t.toString(), contains('labelColumn: name'));
    expect(t.toString(), contains('height: 40.0'));
  });

  test(
    'explicit labelColumn on aggregate column without total shows label',
    () {
      final plan = MzColumnPlan(_columns);
      const totals = <Object, Object?>{};
      const footer = MzTableFooter.totals(
        totals: totals,
        label: 'Summary',
        labelColumn: 'n',
      );
      expect(footer.textOf(plan, plan.leaves[2], 600), 'Summary');
      expect(footer.textOf(plan, plan.leaves[0], 600), isNull);
      const footerWithTotal = MzTableFooter.totals(
        totals: {'n': 99},
        label: 'Summary',
        labelColumn: 'n',
      );
      expect(footerWithTotal.textOf(plan, plan.leaves[2], 600), '99');
      expect(footer.totalsText, footer.totalsText);
      expect(footer.totalsText.hashCode, footer.totalsText.hashCode);
      expect(footer.totalsText, isNot(footerWithTotal.totalsText));
    },
  );
}

// ---- where the label of the totals goes ----

/// A column named [id], with a total when [sums].
MzColumn _data(
  String id, {
  MzColumnPin pin = MzColumnPin.none,
  bool sums = false,
  bool hidden = false,
}) => MzColumn(
  id: id,
  title: id,
  text: nameOf,
  width: const MzColumnWidth.fixed(100),
  pin: pin,
  hidden: hidden,
  aggregate: sums ? MzAggregate.sum : null,
);

/// A table with every column that holds no data before [columns]: a drag
/// handle, checkboxes and row numbers.
Widget _totalsTable(
  List<MzColumnNode> columns, {
  Map<Object, Object?> totals = const {'amount': 7},
  MzPinBudget? budget,
}) => MzTable.builder(
  rowCount: 3,
  rowKey: (row) => row,
  indexOfRowKey: (key) => key as int,
  columns: [
    MzColumn.rowNumber(id: '#'),
    ...columns,
  ],
  rowReordering: MzRowReordering(onReorder: (_) {}, pickup: MzRowPickup.handle),
  selection: MzTableSelection.rows(
    selected: MzSelectedRows.none,
    onChanged: (_) {},
    checkboxColumn: const MzCheckboxColumn(),
  ),
  pinning: MzTablePinning(budget: budget),
  performance: const MzTablePerformance(columnCacheExtent: 5000),
  footer: MzTableFooter.totals(totals: totals),
);

RenderMzTableRow _footerOf(WidgetTester tester) =>
    rowsOf(tester, role: MzTableRowRole.footer).single;

/// The column whose footer cell says 'Total'.
Object? _labelled(WidgetTester tester) => [
  for (final MapEntry(:key, :value) in _footerOf(tester).debugCellTexts.entries)
    if (value == MzTableFooter.defaultLabel) key,
].singleOrNull;

void _run3() {
  group('the label of the totals', () {
    for (final direction in TextDirection.values) {
      testWidgets('goes past the columns without data, whole '
          '(${direction.name})', (tester) async {
        await pumpApp(
          tester,
          _totalsTable([_data('name'), _data('amount', sums: true)]),
          direction: direction,
        );
        final footer = _footerOf(tester);
        expect(
          footer.debugCellRects.keys,
          containsAll(['select', '#', MzRowReordering.handleColumnId]),
        );
        expect(footer.debugCellTexts, {'name': 'Total', 'amount': '7'});
      });
    }

    testWidgets('goes past a column with a total, and stays away where each '
        'has one', (tester) async {
      await pumpApp(
        tester,
        _totalsTable([_data('amount', sums: true), _data('name')]),
      );
      expect(_footerOf(tester).debugCellTexts, {
        'amount': '7',
        'name': 'Total',
      });
      await pumpApp(tester, _totalsTable([_data('amount', sums: true)]));
      expect(_footerOf(tester).debugCellTexts, {'amount': '7'});
    });

    testWidgets('leaves its column to a total given for it', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(
        tester,
        _totalsTable(
          [_data('name'), _data('city')],
          totals: const {'name': 12},
        ),
      );
      expect(_footerOf(tester).debugCellTexts, {'name': '12', 'city': 'Total'});
      expect(
        find.semantics.byLabel('12').evaluate().single,
        matchesSemantics(label: '12', hint: 'name'),
      );
      semantics.dispose();
    });

    testWidgets('follows the columns that are hidden and moved', (
      tester,
    ) async {
      Future<Object?> labelled(List<MzColumnNode> columns) async {
        await pumpApp(tester, _totalsTable(columns));
        return _labelled(tester);
      }

      expect(await labelled([_data('name'), _data('city')]), 'name');
      expect(
        await labelled([_data('name', hidden: true), _data('city')]),
        'city',
      );
      expect(await labelled([_data('city'), _data('name')]), 'city');
    });

    testWidgets('goes with the first column drawn as a narrow table releases a '
        'pin', (tester) async {
      final table = _totalsTable(
        [
          _data('name'),
          _data('region', pin: MzColumnPin.leading),
          _data('amount', sums: true),
        ],
        budget: const MzPinBudget(minBody: MzPinExtent.pixels(200)),
      );
      await pumpApp(tester, table);
      expect(_labelled(tester), 'region');
      tester.view.physicalSize = const Size(320, 600);
      await tester.pump();
      expect(_labelled(tester), 'name');
      tester.view.physicalSize = const Size(800, 600);
      await tester.pump();
      expect(_labelled(tester), 'region');
    });

    for (final seed in fuzzSeeds(12)) {
      testWidgets('is in the first column drawn with data and no total '
          '(seed $seed)', (tester) async {
        final random = math.Random(seed);
        for (var step = 0; step < 6; step++) {
          final columns = [
            for (var i = 0; i < 5; i++)
              _data(
                'c$i',
                pin: random.nextBool() ? MzColumnPin.leading : MzColumnPin.none,
                sums: random.nextInt(3) == 0,
                hidden: random.nextInt(5) == 0,
              ),
          ]..shuffle(random);
          final given = 'c${random.nextInt(5)}';
          await pumpApp(
            tester,
            _totalsTable(
              columns,
              totals: {given: 1},
              budget: const MzPinBudget(minBody: MzPinExtent.pixels(150)),
            ),
            size: Size(200 + 100.0 * random.nextInt(7), 600),
            direction: TextDirection.values[random.nextInt(2)],
          );
          final footer = _footerOf(tester);
          final free = [
            for (final column in columns)
              if (!column.hidden &&
                  column.aggregate == null &&
                  column.id != given)
                column.id,
          ];
          final drawn = footer.debugCellRects.entries.toList()
            ..sort((a, b) => a.value.left.compareTo(b.value.left));
          final ids = [
            for (final cell in footer.rtl ? drawn.reversed : drawn) cell.key,
          ];
          expect(
            _labelled(tester),
            ids.where(free.contains).firstOrNull,
            reason: 'step $step: $ids, without a total $free',
          );
        }
      });
    }
  });
}
