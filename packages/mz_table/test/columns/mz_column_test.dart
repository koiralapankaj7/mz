import 'dart:ui' show Tristate;

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column.dart'
    show mzColumnMeasurer, mzColumnPlaceOf, mzOrderLeaves;
import 'package:mz_table/src/rendering/mz_text_cache.dart' show MzTextCache;

import '../support/clipboard_harness.dart';
import '../support/grouped_rows.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';
import '../support/value_semantics.dart';

void main() {
  _run0(); // mz_column
  _run1(); // mz_column_aggregate
  _run2(); // mz_column_enabled_of
  _run3(); // mz_column_flags
  _run4(); // mz_column_format
  _run5(); // mz_column_place
  _run6(); // mz_column_row_number
  _run7(); // mz_column_style
  _run8(); // mz_column_style_values
  _run9(); // mz_column_text
}

// ---- columns/mz_column_test.dart ----
// MzColumn's own defaults (ported from the legacy file's value cases) and
// the index-based callbacks (blueprint §3: each reads a row index; no
// `write`, no `<T>`), and the painted case: a numeric column's text at
// the cell end, header and rows.

void _run0() {
  test('a column without an id is known by its title', () {
    const column = MzColumn(title: 'Price');
    expect(column.id, 'Price');
    expect(column.label, 'Price');
    expect(const MzColumn(id: 'p', title: 'Price').id, 'p');
    expect(() => MzColumn(text: (i) => '$i'), throwsAssertionError);
  });

  test('a numeric column aligns its text and header to the end', () {
    const plain = MzColumn(id: 'a');
    expect(plain.numeric, isFalse);
    expect(plain.textAlignment, AlignmentDirectional.centerStart);
    expect(plain.headerAlignment, isNull);

    const numeric = MzColumn(id: 'a', numeric: true);
    expect(numeric.textAlignment, AlignmentDirectional.centerEnd);
    expect(numeric.headerAlignment, AlignmentDirectional.centerEnd);

    // Its own alignments win.
    const own = MzColumn(
      id: 'a',
      numeric: true,
      cellStyle: MzCellStyle(alignment: Alignment.center),
      headerStyle: MzCellStyle(alignment: Alignment.topLeft),
    );
    expect(own.textAlignment, Alignment.center);
    expect(own.headerAlignment, Alignment.topLeft);
    expect(plain.copyWith(numeric: true).numeric, isTrue);
  });

  test('the callbacks read a row index', () {
    final names = ['Ada', 'Grace'];
    final column = MzColumn(
      id: 'name',
      text: (row) => names[row],
      value: (row) => names[row].length,
      cellFormat: (row) => row.isEven ? const MzCellStyle() : null,
      tooltip: (row) => 'row $row',
      spanRowsWhen: (above, below) => names[above] == names[below],
    );
    expect(column.text!(1), 'Grace');
    expect(column.value!(0), 3);
    expect(column.cellFormat!(1), isNull);
    expect(column.tooltip!(0), 'row 0');
    expect(column.spansRows, isTrue);
    expect(column.spanRowsWhen!(0, 1), isFalse);
    expect(column.showsData, isTrue);
  });

  test('a width defaults to flex; a row-number column is pinned and fixed', () {
    expect(const MzColumn(id: 'a').width, const MzColumnWidth.flex());
    final numbers = MzColumn.rowNumber();
    expect(numbers.id, MzColumn.rowNumberId);
    expect(numbers.pin, MzColumnPin.leading);
    expect(numbers.width, const MzColumnWidth.fixed(48));
    expect(numbers.numeric, isTrue);
    expect(numbers.actions, isEmpty);
    expect(numbers.rowNumberStart, 1);
  });

  test('defaultFormat writes numbers without noise', () {
    expect(MzColumn.defaultFormat(null), '');
    expect(MzColumn.defaultFormat(3.0), '3');
    expect(MzColumn.defaultFormat(-0.001), '0.00');
    expect(MzColumn.defaultFormat(2.345), '2.35');
    expect(MzColumn.defaultFormat('x'), 'x');
  });

  test("a measure lays text out through the table's cache", () {
    final cache = MzTextCache();
    addTearDown(cache.dispose);
    final measure = MzCellMeasure(
      textCache: cache,
      style: const TextStyle(fontSize: 10),
    );
    final wide = measure.text('wide text');
    expect(wide, greaterThan(measure.text('w')));
    expect(cache.misses, 2);
    measure.text('wide text');
    expect(cache.hits, 1);
  });

  testWidgets('a numeric column paints its text at the cell end', (
    tester,
  ) async {
    Future<(double, double)> textLeft({required bool numeric}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: 1,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 'n',
                      title: 'N',
                      numeric: numeric,
                      width: const MzColumnWidth.fixed(200),
                      text: (i) => '7',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      return (headerLeft(tester, 'N'), textRect(tester, dataRow(0), 'n')!.left);
    }

    final (headerStart, cellStart) = await textLeft(numeric: false);
    final (headerEnd, cellEnd) = await textLeft(numeric: true);
    expect(headerEnd, greaterThan(headerStart + 100), reason: 'the header');
    expect(cellEnd, greaterThan(cellStart + 100), reason: 'the cell');
  });
}

// ---- columns/mz_column_test.dart ----
// MzAggregate, what a column sums up in group and footer rows: its kinds,
// compared by kind. (A custom reduction is the app's data layer's: owner
// call 5 removed MzAggregate.custom.)

void _run1() {
  test('the built-in aggregates name their kind', () {
    expect(MzAggregate.sum.kind, MzAggregateKind.sum);
    expect(MzAggregate.avg.name, 'avg');
    expect(
      [
        MzAggregate.sum,
        MzAggregate.avg,
        MzAggregate.min,
        MzAggregate.max,
      ].map((a) => a.name),
      ['sum', 'avg', 'min', 'max'],
    );
  });

  test('aggregates compare by kind', () {
    for (final kind in MzAggregateKind.values) {
      expect(MzAggregate.count.kind == kind, kind == MzAggregateKind.count);
    }
    expect(MzAggregate.sum, isNot(MzAggregate.count));
    expect(MzAggregate.sum.hashCode, MzAggregateKind.sum.hashCode);
  });
}

// ---- columns/mz_column_test.dart ----
// Per-cell disabled cells (MzColumn.enabledOf): a disabled cell of an
// enabled row resolves its look with WidgetState.disabled and is never
// hovered, takes no cell tap (a finger's or a screen reader's) while its
// row still takes the row's gestures, and tells screen readers it is
// disabled. A tappable enabled cell is a button, painted or widget. Ported
// from legacy/cells/mz_cell_states_test (disabledCells, enabledOf) and
// legacy/cells/mz_cell_test (no gesture on a disabled cell, the button
// role); the cell cursor never focusing a disabled cell is stage 3's.

const _rest = Color(0xff101010);
const _hover = Color(0xff2040c0);
const _off = Color(0xff808080);

const _look = MzCellStyle(
  background: WidgetStateMapper({
    WidgetState.disabled: _off,
    WidgetState.hovered: _hover,
    WidgetState.any: _rest,
  }),
);

/// Two columns of 100, three rows of 30; column b's cell of row 1 is
/// disabled (and, with [widgetCell], b is a widget cell).
Widget _table({MzTableGestures? gestures, bool widgetCell = false}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: 200,
    height: 200,
    child: MzTable.builder(
      rowCount: 3,
      rowKey: (i) => i,
      itemExtent: 30,
      indexOfRowKey: (key) => key as int,
      columns: [
        MzColumn(
          id: 'a',
          width: const MzColumnWidth.fixed(100),
          text: (i) => 'a$i',
        ),
        MzColumn(
          id: 'b',
          width: const MzColumnWidth.fixed(100),
          text: (i) => 'b$i',
          cellBuilder: widgetCell
              ? (context, cell) => Text('w${cell.row}')
              : null,
          enabledOf: (row) => row != 1,
        ),
      ],
      gestures: gestures,
      style: MzTableStyle(cell: (_) => _look),
    ),
  ),
);

Offset _at(WidgetTester tester, int row, int column) {
  final rect = tester.getRect(dataRow(row));
  return Offset(rect.left + column * 100 + 50, rect.center.dy);
}

/// The fills data row [row] paints in place of its cells, by color.
List<Color> _fills(WidgetTester tester, int row) {
  final fills = <Color>[];
  expect(
    tester.renderObject(dataRow(row)),
    paints..everything((method, args) {
      if (method == #drawRect &&
          args.length == 2 &&
          args[0] is Rect &&
          (args[0] as Rect).width == 100 &&
          args[1] is Paint &&
          (args[1] as Paint).style == PaintingStyle.fill) {
        fills.add(Color((args[1] as Paint).color.toARGB32()));
      }
      return true;
    }),
  );
  return fills;
}

/// The cell nodes of data row [row] (100 wide at its height), each with
/// the node a screen reader taps: the cell's own, or the widget cell's
/// node inside it.
List<(SemanticsData, SemanticsData)> _cells(WidgetTester tester, int row) {
  final top = tester.getRect(dataRow(row)).top;
  final found = <(SemanticsData, SemanticsData)>[];
  void visit(SemanticsNode node, Matrix4 parent) {
    final transform = parent.clone();
    if (node.transform case final own?) transform.multiply(own);
    final rect = MatrixUtils.transformRect(transform, node.rect);
    if (!node.isMergedIntoParent &&
        node.rect.width == 100 &&
        (rect.top - top).abs() < 0.5 &&
        node.getSemanticsData().role == SemanticsRole.cell) {
      var target = node;
      node.visitChildren((child) {
        if (child.rect.width == 100) target = child;
        return true;
      });
      found.add((node.getSemanticsData(), target.getSemanticsData()));
    }
    node.visitChildren((child) {
      visit(child, transform);
      return true;
    });
  }

  for (final view in tester.binding.renderViews) {
    visit(view.owner!.semanticsOwner!.rootSemanticsNode!, Matrix4.identity());
  }
  return found;
}

void _run2() {
  testWidgets('a disabled cell resolves disabled and is never hovered', (
    tester,
  ) async {
    await pumpApp(tester, _table());
    expect(_fills(tester, 0), [_rest, _rest]);
    expect(_fills(tester, 1), [_rest, _off]);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(_at(tester, 1, 1));
    await tester.pump();
    expect(_fills(tester, 1), [_rest, _off]);
    await mouse.moveTo(_at(tester, 1, 0));
    await tester.pump();
    expect(_fills(tester, 1), [_hover, _off]);
    // The same column's enabled cell of another row is hovered.
    await mouse.moveTo(_at(tester, 0, 1));
    await tester.pump();
    expect(_fills(tester, 0), [_rest, _hover]);
  });

  for (final widgetCell in [false, true]) {
    final kind = widgetCell ? 'widget' : 'painted';
    testWidgets('a disabled $kind cell takes no cell tap, its row still '
        'takes the row gestures', (tester) async {
      final calls = <String>[];
      await pumpApp(
        tester,
        _table(
          widgetCell: widgetCell,
          gestures: MzTableGestures(
            onCellTap: (d) {
              calls.add('cell ${d.index} ${d.column}');
              return .forwarded;
            },
            onRowTap: (d) {
              calls.add('row ${d.index}');
              return .forwarded;
            },
            onRowLongPress: (d) {
              calls.add('long ${d.index}');
              return .forwarded;
            },
          ),
        ),
      );
      await tester.tapAt(_at(tester, 1, 1));
      await tester.pump(kDoubleTapTimeout);
      await tester.longPressAt(_at(tester, 1, 1));
      await tester.pump(kDoubleTapTimeout);
      expect(calls, ['row 1', 'long 1']);
      calls.clear();
      await tester.tapAt(_at(tester, 0, 1));
      await tester.pump(kDoubleTapTimeout);
      await tester.tapAt(_at(tester, 1, 0));
      await tester.pump(kDoubleTapTimeout);
      expect(calls, ['cell 0 b', 'row 0', 'cell 1 a', 'row 1']);
    });

    testWidgets('a disabled $kind cell tells screen readers, and an enabled '
        'tappable one is a button', (tester) async {
      await withSemantics(tester, () async {
        final taps = <String>[];
        await pumpApp(
          tester,
          _table(
            widgetCell: widgetCell,
            gestures: MzTableGestures(
              onCellTap: (d) {
                taps.add('${d.index} ${d.column}');
                return .forwarded;
              },
            ),
          ),
        );
        final row1 = _cells(tester, 1);
        expect(row1, hasLength(2));
        final (disabled, untapped) = row1.firstWhere(
          (c) => c.$1.flagsCollection.isEnabled == Tristate.isFalse,
        );
        expect(disabled.hasAction(SemanticsAction.tap), isFalse);
        expect(untapped.hasAction(SemanticsAction.tap), isFalse);
        expect(untapped.flagsCollection.isButton, isFalse);
        final row0 = _cells(tester, 0);
        expect(row0, hasLength(2));
        for (final (cell, target) in row0) {
          expect(cell.flagsCollection.isEnabled, isNot(Tristate.isFalse));
          expect(target.hasAction(SemanticsAction.tap), isTrue);
          expect(target.flagsCollection.isButton, isTrue);
        }
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      });
    });
  }
}

// ---- columns/mz_column_test.dart ----
// MzColumn's hidden, actions and data.
//
// The port of test/legacy/columns/mz_column_test.dart. "hidden
// hides a column" reads the plan of the app's columns (the legacy
// layout's setVisible and setColumns are new columns from the app). What
// waits for its stage:
//
//  * "a column that is not pinnable keeps its section on reorder": column
//    reorder (stage 6);
//  * MzSelectionColumn's actions: the checkbox column (stage 2);
//  * "in the table" (column menu, column panel): stages 6 and 7.
//
// "flags and data take part in equality" is rewritten to the contract:
// nothing compares columns (R13, MzColumn has no ==), so the test reads
// each flag and the data back from the column.

MzColumn _column(
  String id, {
  bool hidden = false,
  bool hideable = true,
  bool pinnable = true,
  bool showMenu = true,
  bool selectable = true,
  MzColumnPin pin = MzColumnPin.none,
}) => MzColumn(
  id: id,
  title: id.toUpperCase(),
  width: const MzColumnWidth.fixed(100),
  pin: pin,
  text: (i) => '$i',
  hidden: hidden,
  actions: {
    MzColumnAction.resize,
    MzColumnAction.reorder,
    if (pinnable) MzColumnAction.pin,
    if (hideable) MzColumnAction.hide,
    if (selectable) MzColumnAction.select,
    if (showMenu) MzColumnAction.menu,
  },
);

List<Object> _ids(MzColumnPlan plan) => [for (final c in plan.leaves) c.id];

void _run3() {
  // hidden is the app's: the columns the app passes say which show (a
  // person's choice is the app's to keep, applied from its event).
  test('hidden hides a column', () {
    final plan = MzColumnPlan([_column('a'), _column('b', hidden: true)]);
    expect(_ids(plan), ['a']);
    expect(plan.columnById('b')!.hidden, isTrue);

    expect(_ids(MzColumnPlan([_column('a'), _column('b')])), ['a', 'b']);
    expect(
      _ids(
        MzColumnPlan([
          _column('a'),
          _column('b', hidden: true),
          _column('c', hidden: true),
        ]),
      ),
      ['a'],
    );
  });

  test('MzColumn.actions is the one place a column opts out', () {
    // Everything but minimizing by default; the table's own columns opt
    // out of everything.
    expect(const MzColumn(id: 'a').actions, MzColumnAction.defaults);
    expect(MzColumnAction.defaults, isNot(contains(MzColumnAction.minimize)));
    expect(
      const MzColumn(
        id: 'a',
        actions: {MzColumnAction.menu, MzColumnAction.hide},
      ).actions,
      {MzColumnAction.hide, MzColumnAction.menu},
    );
    expect(MzColumn.rowNumber().actions, isEmpty);
  });

  test("flags and data are the column's own", () {
    expect(_column('a').actions, contains(MzColumnAction.hide));
    expect(
      _column('a', hideable: false).actions,
      isNot(contains(MzColumnAction.hide)),
    );
    expect(
      _column('a', pinnable: false).actions,
      isNot(contains(MzColumnAction.pin)),
    );
    expect(
      _column('a', showMenu: false).actions,
      isNot(contains(MzColumnAction.menu)),
    );
    expect(
      _column('a', selectable: false).actions,
      isNot(contains(MzColumnAction.select)),
    );
    expect(_column('a').hidden, isFalse);
    expect(_column('a', hidden: true).hidden, isTrue);
    MzColumn withData(Object? data) =>
        MzColumn(id: 'a', width: const MzColumnWidth.fixed(1), data: data);
    expect(withData('x').data, 'x');
    expect(withData('y').data, 'y');
  });
}

// ---- columns/mz_column_test.dart ----
// MzColumn.defaultFormat and MzColumn.cellFormat, painted by the rows.
//
// The port of test/legacy/columns/mz_column_test.dart (rows by
// index). The legacy test called the row widget's cell painter; the
// new rows read cellFormat as they lay out and paint, so the test reads
// what the row paints (the background) and the style its text was laid
// out in. "a new data revision" moves the delegate's dataVersion, the
// rows' revision of the new delegate.

typedef _R = ({int id, String team, int amount});

void _run4() {
  test('the default format writes no minus sign on a zero', () {
    expect(MzColumn.defaultFormat(-0.0), '0');
    expect(MzColumn.defaultFormat(0.3 - 0.1 - 0.2), '0.00');
    expect(MzColumn.defaultFormat(-0.004), '0.00');
    expect(MzColumn.defaultFormat(-0.005), '-0.01');
    expect(MzColumn.defaultFormat(-0.25), '-0.25');
    expect(MzColumn.defaultFormat(-3.0), '-3');
    expect(MzColumn.defaultFormat(-7), '-7');
    expect(MzColumn.defaultFormat(1.5), '1.50');
  });

  testWidgets('conditional formatting paints the cell', (tester) async {
    const rows = <_R>[
      (id: 1, team: 'a', amount: -5),
      (id: 2, team: 'a', amount: 5),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: SizedBox(
            width: 300,
            height: 300,
            child: MzTable.builder(
              rowCount: rows.length,
              rowKey: (i) => rows[i].id,
              columns: [
                MzColumn(
                  id: 'amount',
                  width: const MzColumnWidth.fixed(120),
                  value: (i) => rows[i].amount,
                  cellFormat: (i) => rows[i].amount < 0
                      ? MzCellStyle.from(
                          background: const Color(0xffffeeee),
                          textStyle: const TextStyle(color: Color(0xffd32f2f)),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final negative = renderRow(tester, dataRow(0));
    final positive = renderRow(tester, dataRow(1));
    expect(negative, paints..rect(color: const Color(0xffffeeee)));
    expect(negative.debugTextStyles['amount']?.color, const Color(0xffd32f2f));
    expect(positive, isNot(paints..rect(color: const Color(0xffffeeee))));
    expect(
      positive.debugTextStyles['amount']?.color,
      isNot(const Color(0xffd32f2f)),
    );
  });

  testWidgets('a new data revision repaints changed cell formats', (
    tester,
  ) async {
    const mark = Color(0xffffcc00);
    final marked = <int>{};
    const rows = <_R>[
      (id: 1, team: 'a', amount: 1),
      (id: 2, team: 'b', amount: 2),
    ];
    final columns = [
      MzColumn(
        id: 'team',
        width: const MzColumnWidth.fixed(120),
        text: (i) => rows[i].team,
        cellFormat: (i) => marked.contains(rows[i].id)
            ? MzCellStyle.from(background: mark)
            : null,
      ),
    ];
    Widget table(int revision) => MaterialApp(
      home: Material(
        child: SizedBox(
          width: 300,
          height: 300,
          // The old data's revision: the rows' version on a delegate.
          child: MzTable(
            columns: columns,
            delegate: MzTableBuilderDelegate(
              rowCount: rows.length,
              rowKey: (i) => rows[i].id,
              dataVersion: revision,
            ),
          ),
        ),
      ),
    );
    RenderObject rowOf(int id) =>
        tester.renderObject(dataRow(rows.indexWhere((r) => r.id == id)));
    await tester.pumpWidget(table(0));
    expect(rowOf(1), isNot(paints..rect(color: mark)));
    marked.add(1);
    await tester.pumpWidget(table(1));
    expect(rowOf(1), paints..rect(color: mark));
    expect(rowOf(2), isNot(paints..rect(color: mark)));
    marked
      ..clear()
      ..add(2);
    await tester.pumpWidget(table(2));
    expect(rowOf(1), isNot(paints..rect(color: mark)));
    expect(rowOf(2), paints..rect(color: mark));
  });

  testWidgets('scrolled-past group rows stay under the header while '
      'scrolling', (tester) async {
    final semantics = tester.ensureSemantics();
    final entries = <Object?>[
      tableGroup('A', columnId: 'team', count: 40),
      for (var i = 0; i < 40; i++) i,
    ];
    await pumpGrouped(
      tester,
      MzTable(
        columns: [
          MzColumn(
            id: 'team',
            width: const MzColumnWidth.fixed(200),
            text: (i) => 'A ${entries[i]}',
          ),
        ],
        delegate: GroupedRows(entries, keyOf: (e) => e),
        grouping: const MzTableGrouping(),
      ),
      width: 300,
      height: 300,
    );
    expect(find.semantics.byLabel('A (40)'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pump();
    // Scrolled well past the group row, which stays pinned.
    expect(find.semantics.byLabel('A 0'), findsNothing);
    expect(find.semantics.byLabel('A (40)'), findsOneWidget);
    semantics.dispose();
  });
}

// ---- columns/mz_column_test.dart ----
// A column that does not show keeps its place between its shown
// neighbours (`mzColumnPlaceOf`, the one clamp on read): the cursor's
// moves and a cell range's copy when the app hides their column (audit 7,
// C7-4 and C7-5), and a column list changed in place (C7-8). Guards
// ported from the audit's repro.

class _Host extends StatefulWidget {
  const _Host({required this.controller});
  final MzTableController controller;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final hidden = <String>{};
  final pins = <String, MzColumnPin>{};
  // The app's list, kept and changed in place for the last case.
  final List<MzColumnNode> inPlace = [];
  bool useInPlace = false;

  List<MzColumnNode> get columns => [
    for (final id in ['a', 'b', 'c', 'd'])
      MzColumn(
        id: id,
        title: id.toUpperCase(),
        width: const MzColumnWidth.fixed(100),
        hidden: hidden.contains(id),
        pin: pins[id] ?? MzColumnPin.none,
        text: (row) => '$id$row',
      ),
  ];

  void update(VoidCallback f) => setState(f);

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 500,
          height: 300,
          child: MzTable.builder(
            rowCount: 6,
            rowKey: (i) => i,
            controller: widget.controller,
            itemExtent: 30,
            columns: useInPlace ? inPlace : columns,
            navigation: const MzTableNavigation.cells(),
            selection: const MzTableSelection.cells(),
            clipboard: const MzTableClipboard(),
          ),
        ),
      ),
    ),
  );
}

Future<(MzTableController, _HostState)> _pump(
  WidgetTester tester, {
  Map<String, MzColumnPin> pins = const {},
}) async {
  final c = MzTableController();
  addTearDown(c.dispose);
  await tester.pumpWidget(_Host(controller: c));
  final state = tester.state<_HostState>(find.byType(_Host));
  if (pins.isNotEmpty) {
    state.update(() => state.pins.addAll(pins));
    await tester.pump();
  }
  tester
      .widget<Focus>(
        find.byWidgetPredicate(
          (w) => w is Focus && w.focusNode?.debugLabel == 'MzTable',
        ),
      )
      .focusNode!
      .requestFocus();
  await tester.pump();
  return (c, state);
}

void _run5() {
  for (final (key, want) in [
    (LogicalKeyboardKey.arrowRight, 'c'),
    (LogicalKeyboardKey.tab, 'c'),
    (LogicalKeyboardKey.arrowLeft, 'a'),
  ]) {
    testWidgets('cursor on b, app hides b, ${key.keyLabel} goes to $want', (
      tester,
    ) async {
      final (c, state) = await _pump(tester);
      c.cursor.focusCell(1, 'b', rowKey: 1);
      await tester.pump();
      state.update(() => state.hidden.add('b'));
      await tester.pump();
      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(c.cursor.value?.column, want);
    });
  }

  testWidgets('range a1:c2, app hides a: the range still shows/copies b..c', (
    tester,
  ) async {
    final clip = TestClipboard()..install(tester);
    final (c, state) = await _pump(tester);
    c.cursor.focusCell(1, 'b', rowKey: 1);
    c.range.setRange(const MzCellRange(1, 'a', 2, 'c'));
    await tester.pump();
    await command(tester, LogicalKeyboardKey.keyC);
    await tester.pump();
    final before = clip.text;
    clip.text = null;
    state.update(() => state.hidden.add('a'));
    await tester.pump();
    await command(tester, LogicalKeyboardKey.keyC);
    await tester.pump();
    expect(before, 'a1\tb1\tc1\na2\tb2\tc2');
    expect(
      clip.text,
      'b1\tc1\nb2\tc2',
      reason: 'the range clamps to the shown columns inside it',
    );
  });

  // Audit 8 L8-1: a hidden column keeps its place in the order the columns
  // show, its pin placing it: b pinned trailing shows a, c, d, b.
  for (final (key, want) in [
    (LogicalKeyboardKey.arrowLeft, 'd'),
    (LogicalKeyboardKey.arrowRight, 'd'),
  ]) {
    testWidgets('b pinned trailing, cursor on b, app hides b, '
        '${key.keyLabel} goes to $want', (tester) async {
      final (c, state) = await _pump(tester, pins: {'b': MzColumnPin.trailing});
      c.cursor.focusCell(1, 'b', rowKey: 1);
      await tester.pump();
      state.update(() => state.hidden.add('b'));
      await tester.pump();
      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(c.cursor.value?.column, want);
    });
  }

  testWidgets('b pinned trailing, range c1:b2, app hides b: copies c..d', (
    tester,
  ) async {
    final clip = TestClipboard()..install(tester);
    final (c, state) = await _pump(tester, pins: {'b': MzColumnPin.trailing});
    c.cursor.focusCell(1, 'c', rowKey: 1);
    c.range.setRange(const MzCellRange(1, 'c', 2, 'b'));
    await tester.pump();
    await command(tester, LogicalKeyboardKey.keyC);
    await tester.pump();
    final before = clip.text;
    clip.text = null;
    state.update(() => state.hidden.add('b'));
    await tester.pump();
    await command(tester, LogicalKeyboardKey.keyC);
    await tester.pump();
    expect(before, 'c1\td1\tb1\nc2\td2\tb2');
    expect(clip.text, 'c1\td1\nc2\td2');
  });

  testWidgets('columns list changed in place + setState: the table shows it '
      '(a table that keeps no copy of its columns)', (tester) async {
    final (_, state) = await _pump(tester);
    state.update(() {
      state.inPlace.addAll(state.columns);
      state.useInPlace = true;
    });
    await tester.pump();
    expect(planOf(tester).allLeaves.length, 4);
    state.update(state.inPlace.removeLast);
    await tester.pump();
    await tester.pump();
    final stillShown = planOf(tester).allLeaves.any((c) => c.id == 'd');
    expect(stillShown, isFalse);
    // The column plan kept across builds is audit 7's C7-8 (root cause R3),
    // which its own fix removes.
  });
}

// ---- columns/mz_column_test.dart ----
// MzColumn.rowNumber: the row-number column's defaults, and the numbers
// the rows show, by place.
//
// The port of test/legacy/columns/mz_column_test.dart (rows by
// index; the test reads the numbers the rows paint, not the semantics
// labels). The defaults test compared two
// columns with ==; nothing compares columns now (R13), so it reads the
// start back instead.

const _names = ['Ada', 'Bo', 'Cy'];

List<MzColumnNode> _columns({int start = 1}) => [
  MzColumn.rowNumber(start: start),
  MzColumn(
    id: 'name',
    title: 'Name',
    width: const MzColumnWidth.fixed(120),
    text: (i) => _names[i % _names.length],
  ),
];

Future<void> _pump_6(
  WidgetTester tester, {
  required int rowCount,
  Object? Function(int)? rowKey,
  int start = 1,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: 400,
        height: 300,
        child: MzTable.builder(
          rowCount: rowCount,
          rowKey: rowKey,
          columns: _columns(start: start),
        ),
      ),
    ),
  ),
);

List<String?> _rowTexts(WidgetTester tester) =>
    columnTexts(tester, MzColumn.rowNumberId);

void _run6() {
  testWidgets('defaults: leading pin, fixed, locked', (tester) async {
    final column = MzColumn.rowNumber();
    expect(column.id, MzColumn.rowNumberId);
    expect(column.rowNumberStart, 1);
    expect(column.pin, MzColumnPin.leading);
    expect(column.actions, isEmpty);
    expect(MzColumn.rowNumber(start: 0).rowNumberStart, 0);
  });

  testWidgets('numbers item rows in shown order', (tester) async {
    await _pump_6(tester, rowCount: 3, rowKey: (i) => [3, 1, 2][i]);
    expect(_rowTexts(tester), ['1', '2', '3']);
  });

  testWidgets('start sets the first number', (tester) async {
    await _pump_6(tester, rowCount: 2, rowKey: (i) => i, start: 0);
    expect(_rowTexts(tester), ['0', '1']);
  });

  testWidgets('numbers follow new rows', (tester) async {
    await _pump_6(tester, rowCount: 2, rowKey: (i) => [1, 2][i]);
    await _pump_6(tester, rowCount: 3, rowKey: (i) => [3, 2, 1][i]);
    expect(_rowTexts(tester), ['1', '2', '3']);
  });

  testWidgets('equal items each take the number of their place', (
    tester,
  ) async {
    // The number is the row's place, not the item's: the same item shown
    // twice is numbered twice.
    await _pump_6(tester, rowCount: 3);
    expect(_rowTexts(tester), ['1', '2', '3']);
  });

  // Data rows are numbered, group rows are not, as legacy (which kept a
  // group index): the delegate tells a data row's place among the data
  // rows (MzTableDelegate.itemIndexOf, st5e ruling 1).
  group('group rows', () {
    Future<void> pumpGrouped(WidgetTester tester, List<Object?> entries) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable(
                  delegate: GroupedRows(entries),
                  grouping: const MzTableGrouping(),
                  columns: [
                    MzColumn.rowNumber(),
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => '${entries[i]}',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    testWidgets('are not counted', (tester) async {
      await pumpGrouped(tester, [
        tableGroup('A', count: 2),
        'Ada',
        'Bo',
        tableGroup('C'),
        'Cy',
      ]);
      expect(_rowTexts(tester), ['1', '2', '3']);
      expect(columnTexts(tester, 'name'), ['Ada', 'Bo', 'Cy']);
    });

    testWidgets('a regrouping that changes the row count numbers the rows '
        'again, without a data version', (tester) async {
      await pumpGrouped(tester, [
        tableGroup('A', count: 2),
        'Ada',
        'Bo',
        tableGroup('C'),
        'Cy',
      ]);
      await pumpGrouped(tester, [tableGroup('A', count: 3), 'Ada', 'Bo', 'Cy']);
      expect(_rowTexts(tester), ['1', '2', '3']);
    });
  });
}

// ---- columns/mz_column_test.dart ----
// MzTableStyle.column on the table: a highlighted style paints its column in
// every row (its decoration, else the theme's), a hover-only style does
// not, each style paints its own column, and the highlight follows a new
// theme and its column's new place.
//
// The port of test/legacy/columns/mz_column_test.dart (rows by
// index). The legacy "follows" tests read the row widget's look and
// highlighted set; the new rows read the style as they paint, so they
// read what the row paints. The mouse parts (onEnter / onExit, the
// hoverDecoration group) need hover (stage 2).

const _fill = Color(0xff3060c0);
const _other = Color(0xff20a040);

const _people = [
  ('Ann', 'Oslo', 31),
  ('Bob', 'Rome', 25),
  ('Cid', 'Lima', 40),
  ('Dee', 'Oslo', 19),
  ('Eve', 'Kyiv', 52),
];

/// The legacy harness's person columns: name, city and age, 100 wide.
List<MzColumnNode> _personColumns() => [
  for (final id in ['name', 'city', 'age'])
    MzColumn(
      id: id,
      title: id[0].toUpperCase() + id.substring(1),
      width: const MzColumnWidth.fixed(100),
      text: (i) => switch (id) {
        'name' => _people[i].$1,
        'city' => _people[i].$2,
        _ => '${_people[i].$3}',
      },
    ),
];

Widget _table_7(MzColumnStyleBuilder? spans) => MzTable.builder(
  rowCount: _people.length,
  rowKey: (i) => i,
  columns: _personColumns(),
  style: MzTableStyle(column: spans),
);

RenderObject _row(WidgetTester tester) => tester.renderObject(dataRow(0));

void _run7() {
  testWidgets('without spans nothing is highlighted', (tester) async {
    await pumpTable(tester, _table_7(null));
    expect(_row(tester), isNot(paints..rect(color: _fill)));
  });

  testWidgets('a span paints its column with its decoration', (tester) async {
    await pumpTable(
      tester,
      _table_7(
        (column) => column == 'city'
            ? const MzColumnStyle(
                decoration: WidgetStatePropertyAll(
                  MzRowDecoration(color: _fill),
                ),
              )
            : null,
      ),
    );
    expect(
      _row(tester),
      paints..rect(rect: const Rect.fromLTWH(100, 0, 100, 30), color: _fill),
    );
  });

  testWidgets("a span without a decoration takes the theme's", (tester) async {
    await pumpTable(
      tester,
      _table_7(
        (column) =>
            column == 'name' ? const MzColumnStyle(highlighted: true) : null,
      ),
      theme: const MzTableThemeData(
        dataRowHeight: 30,
        cellTheme: MzTableCellThemeData(
          highlightedColumnDecoration: MzRowDecoration(color: _fill),
        ),
      ),
    );
    expect(_row(tester), paints..rect(color: _fill));
  });

  testWidgets('a style whose look is for hover only highlights when hovered', (
    tester,
  ) async {
    await pumpTable(
      tester,
      _table_7(
        (column) => column == 'city'
            ? const MzColumnStyle(
                decoration: WidgetStateProperty.fromMap({
                  WidgetState.hovered: MzRowDecoration(color: _fill),
                }),
              )
            : null,
      ),
    );
    expect(_row(tester), isNot(paints..rect(color: _fill)));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await tester.pump();
    final r2 = tester.getRect(dataRow(2));
    // Hover column 'city' (x = 150) on row 2: row 0's 'city' column also
    // resolves WidgetState.hovered.
    await mouse.moveTo(Offset(r2.left + 150, r2.center.dy));
    await tester.pump();
    expect(
      _row(tester),
      paints..rect(rect: const Rect.fromLTWH(100, 0, 100, 30), color: _fill),
    );
  });

  testWidgets('each span paints its column with its own decoration', (
    tester,
  ) async {
    await pumpTable(
      tester,
      _table_7(
        (column) => switch (column) {
          'name' => const MzColumnStyle(
            decoration: WidgetStatePropertyAll(MzRowDecoration(color: _fill)),
          ),
          'age' => const MzColumnStyle(
            decoration: WidgetStatePropertyAll(MzRowDecoration(color: _other)),
          ),
          _ => null,
        },
      ),
    );
    expect(
      _row(tester),
      paints
        ..rect(rect: const Rect.fromLTWH(0, 0, 100, 30), color: _fill)
        ..rect(rect: const Rect.fromLTWH(200, 0, 100, 30), color: _other),
    );
  });

  group('follows', () {
    final columns = <MzColumnNode>[
      for (var c = 0; c < 3; c++)
        MzColumn(
          id: 'c$c',
          title: 'C$c',
          width: const MzColumnWidth.fixed(100),
          text: (r) => 'r$r',
        ),
    ];
    MzColumnStyle? firstColumn(Object id) =>
        id == 'c0' ? const MzColumnStyle(highlighted: true) : null;
    Widget app(Color highlight, {List<MzColumnNode>? order}) => MaterialApp(
      home: Material(
        child: MzTableTheme(
          data: MzTableThemeData(
            dataRowHeight: 30,
            cellTheme: MzTableCellThemeData(
              highlightedColumnDecoration: MzRowDecoration(color: highlight),
            ),
          ),
          child: MzTable.builder(
            rowCount: 5,
            columns: order ?? columns,
            style: MzTableStyle(column: firstColumn),
          ),
        ),
      ),
    );
    RenderObject row(WidgetTester tester) => tester.renderObject(dataRow(1));

    testWidgets("a new theme's highlight", (tester) async {
      await tester.pumpWidget(app(_fill));
      expect(row(tester), paints..rect(color: _fill));
      await tester.pumpWidget(app(_other));
      expect(row(tester), paints..rect(color: _other));
      expect(row(tester), isNot(paints..rect(color: _fill)));
    });

    testWidgets('its column after a reorder', (tester) async {
      await tester.pumpWidget(app(_fill));
      expect(
        row(tester),
        paints..rect(rect: const Rect.fromLTWH(0, 0, 100, 30), color: _fill),
      );
      // The app moves c2 first.
      await tester.pumpWidget(
        app(_fill, order: [columns[2], columns[0], columns[1]]),
      );
      expect(
        row(tester),
        paints..rect(rect: const Rect.fromLTWH(100, 0, 100, 30), color: _fill),
      );
      expect(
        row(tester),
        isNot(
          paints..rect(rect: const Rect.fromLTWH(0, 0, 100, 30), color: _fill),
        ),
      );
    });
  });
}

// ---- columns/mz_column_test.dart ----
// MzColumnStyle as a value: MzTableStyle.column makes one per column, and
// the rows repaint only when a column's style changes, so equality decides.

const _red = MzRowDecoration(color: Color(0xffff0000));
const _blue = MzRowDecoration(color: Color(0xff0000ff));

void _enter(PointerEnterEvent _) {}
void _exit(PointerExitEvent _) {}

void _run8() {
  test('a column style compares by value and describes itself', () {
    const column = MzColumnStyle(
      decoration: WidgetStatePropertyAll(_red),
      highlighted: true,
      onEnter: _enter,
      onExit: _exit,
    );
    expectValueSemantics(
      column,
      MzColumnStyle(
        decoration: const WidgetStatePropertyAll(_red),
        highlighted: column.highlighted,
        onEnter: _enter,
        onExit: _exit,
      ),
      changed: {
        'decoration': const MzColumnStyle(
          decoration: WidgetStatePropertyAll(_blue),
          highlighted: true,
          onEnter: _enter,
          onExit: _exit,
        ),
        'highlighted': const MzColumnStyle(
          decoration: WidgetStatePropertyAll(_red),
          onEnter: _enter,
          onExit: _exit,
        ),
        'onEnter': const MzColumnStyle(
          decoration: WidgetStatePropertyAll(_red),
          highlighted: true,
          onExit: _exit,
        ),
        'onExit': const MzColumnStyle(
          decoration: WidgetStatePropertyAll(_red),
          highlighted: true,
          onEnter: _enter,
        ),
      },
    );
    final text = column.toDiagnosticsNode().toStringDeep();
    expect(text, contains('decoration'));
    expect(text, contains('highlighted'));
  });
}

// ---- columns/mz_column_test.dart ----
// Text columns are painted by the rows; widget columns mount widgets.
//
// The port of test/legacy/columns/mz_column_test.dart (rows by
// index). Contract change: the controller always has its cursor (stage
// 3), so legacy's "editor columns make the cursor" keeps only its tap
// that mounts the editor.

/// The keys off (review list 51: a table that edits takes the keys by
/// default): a press edits at once, as these cases were written for.
const _keysOff = MzTableNavigation.cells(focusMode: MzCellFocusMode.none);

void _run9() {
  final names = [for (var i = 0; i < 50; i++) 'Name $i'];
  late MzTableController controller;
  setUp(() => controller = MzTableController());
  tearDown(() => controller.dispose());

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SizedBox(
          width: 400,
          height: 300,
          child: MzTable.builder(
            rowCount: names.length,
            rowKey: (i) => i,
            controller: controller,
            navigation: _keysOff,
            editing: const MzTableEditing(),
            columns: [
              MzColumn(
                id: 'name',
                width: const MzColumnWidth.fixed(150),
                text: (i) => names[i],
                editor: (context, cell, draft) => TextField(
                  key: ValueKey('editor-${cell.row}'),
                  controller: _textController(names[cell.row]),
                ),
              ),
              MzColumn(
                id: 'id',
                width: const MzColumnWidth.fixed(80),
                text: (i) => '#$i',
                cellStyle: MzCellStyle.from(
                  textStyle: const TextStyle(fontSize: 11),
                  alignment: AlignmentDirectional.centerEnd,
                ),
              ),
              MzColumn(
                id: 'progress',
                width: const MzColumnWidth.fixed(120),
                cellBuilder: (_, vicinity) =>
                    LinearProgressIndicator(value: vicinity.row / 50),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  testWidgets('text columns are painted; widget columns mount widgets', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    // Painted: visible to semantics, no Text widget.
    expect(find.semantics.byLabel('Name 3'), findsOneWidget);
    expect(find.semantics.byLabel('#3'), findsOneWidget);
    expect(find.text('Name 3'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    // Custom widget columns still mount their widget.
    expect(find.byType(LinearProgressIndicator), findsWidgets);
    semantics.dispose();
  });

  testWidgets('a tap on an editor column mounts the editor', (tester) async {
    await pump(tester);
    // Row 2: header 48 + 2 * 48 + half a row.
    await tester.tapAt(const Offset(40, 48 + 2 * 48 + 24));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('editor-2')), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(controller.cursor.value?.active, isTrue);
  });

  testWidgets('cells without an editor never activate', (tester) async {
    await pump(tester);
    await tester.tapAt(const Offset(150 + 40, 48 + 2 * 48 + 24));
    await tester.pump();
    expect(controller.cursor.value?.active ?? false, isFalse);
    expect(find.byType(TextField), findsNothing);
  });

  test('column assertions, toString, placeOf, hiddenGroups, and measurer', () {
    expect(
      () => MzColumn(id: 'x', headerExtent: double.infinity),
      throwsAssertionError,
    );
    const col = MzColumn(id: 'a', title: 'A');
    expect(col.toString(), contains('MzColumn(id: a'));
    const grp = MzColumnGroup(id: 'g', label: 'G', children: [col]);
    expect(grp.toString(), contains('MzColumnGroup(id: g'));
    expect(mzColumnPlaceOf('a', const [], const [col]), (-1, 0));
    // Empty group path in plan does not crash.
    final emptyPlan = MzColumnPlan(const [
      MzColumnGroup(id: 'empty', children: []),
      col,
    ]);
    expect(emptyPlan.leaves, hasLength(1));
    // mzColumnMeasurer ignores non-finite or negative custom widths.
    final cache = MzTextCache();
    addTearDown(cache.clear);
    final m = mzColumnMeasurer(
      rows: const MzTableBuilderDelegate(rowCount: 4),
      cache: cache,
      theme: const MzTableThemeData(),
      textStyle: const TextStyle(fontSize: 14),
      direction: TextDirection.ltr,
      scaler: TextScaler.noScaling,
    );
    final measured = MzColumn(
      id: 'm',
      title: 'M',
      width: const MzColumnWidth.fit(),
      measure: (_, row) => switch (row) {
        0 => double.nan,
        1 => double.infinity,
        2 => -10,
        _ => 80,
      },
    );
    expect(m(measured, [0, 1, 2, 3]), greaterThanOrEqualTo(80));
    expect(
      () => const _BadSubColumn().withWidth(const MzColumnWidth.fixed(50)),
      throwsAssertionError,
    );
    expect(
      mzOrderLeaves(
        const [MzColumnGroup(id: 'empty', children: []), col],
        const ['a'],
      ),
      hasLength(2),
    );
  });
}

class _BadSubColumn extends MzColumn {
  const _BadSubColumn() : super(id: 'bad');
}

/// A text controller disposed when the test ends.
TextEditingController _textController(String text) {
  final controller = TextEditingController(text: text);
  addTearDown(controller.dispose);
  return controller;
}
