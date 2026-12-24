import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/rendering.dart'
    show SemanticsAction, SemanticsData, SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/header/mz_header_cell.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/sorting/mz_table_sorting.dart';

import '../support/perf_harness.dart';
import '../support/selection_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_table_sorting
  _run1(); // mz_table_sorting_key
}

// ---- sorting/mz_table_sorting_test.dart ----
// MzTableSorting on the table: a header tap reports one MzSortChange (the
// column, its new order and the whole new sort; the app sorts its rows),
// Shift+tap adds a key, the sorted headers show their arrows and places,
// and sort keys the app gives are never reported back. Ported from the
// legacy mz_table_sorting_events_test and the taps of
// mz_table_sorting_test: the assertions kept, the setup the index API;
// its sort semantics at the end.

const _ids = ['name', 'city', 'age'];

List<MzColumnNode> _columns() => [
  for (final id in _ids)
    MzColumn(
      id: id,
      title: '${id[0].toUpperCase()}${id.substring(1)}',
      width: const MzColumnWidth.fixed(100),
      text: (i) => '$id $i',
    ),
];

final List<MzColumnNode> _cols = _columns();

// Name and city under one column group, a band above their headers.
final _grouped = <MzColumnNode>[
  MzColumnGroup(id: 'g', label: 'Group', children: [_cols[0], _cols[1]]),
  _cols[2],
];

/// The middle of [id]'s header cell.
Offset _header(WidgetTester tester, Object id) {
  final header = rowsOf(tester, role: MzTableRowRole.header).single;
  final at = 50.0 + 100 * _ids.indexOf(id as String);
  return header.localToGlobal(Offset(at, header.size.height / 2));
}

/// A table that takes the sort it reports, as an app would.
class _App extends StatefulWidget {
  const _App({
    this.initial = const [],
    this.multiSort = true,
    this.triState = true,
    this.canSort,
    this.checkboxes = false,
    this.grouped = false,
  });

  final List<MzSortKey> initial;
  final bool multiSort;
  final bool triState;
  final bool Function(MzColumn column)? canSort;
  final bool checkboxes;
  final bool grouped;

  @override
  State<_App> createState() => _AppState();
}

final _changes = <MzSortChange>[];

class _AppState extends State<_App> {
  late List<MzSortKey> keys = widget.initial;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 600,
      height: 400,
      child: MzTable.builder(
        rowCount: 5,
        // Row selection follows rows by key (mzDebugCheckRowKeys).
        rowKey: (row) => row,
        itemExtent: 30,
        columns: widget.grouped ? _grouped : _cols,
        selection: widget.checkboxes
            ? const MzTableSelection.rows(
                selected: MzSelectedRows.none,
                checkboxColumn: MzCheckboxColumn(),
              )
            : null,
        sorting: MzTableSorting(
          sortKeys: keys,
          multiSort: widget.multiSort,
          triState: widget.triState,
          canSort: widget.canSort,
          onSort: (change) {
            _changes.add(change);
            setState(() => keys = change.keys);
          },
        ),
      ),
    ),
  );
}

Future<void> _tap(WidgetTester tester, Object id, {bool shift = false}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.tapAt(_header(tester, id));
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump(kDoubleTapTimeout);
}

void _run0() {
  setUp(_changes.clear);

  testWidgets('a header tap reports the column and its new order', (
    tester,
  ) async {
    await pumpApp(tester, const _App());
    await _tap(tester, 'city');
    final change = _changes.single;
    expect(change.columnId, 'city');
    expect(change.order, MzSortOrder.ascending);
    expect(change.keys, const [MzSortKey('city')]);
    expect(change.additive, isFalse);
  });

  testWidgets('sort keys the app gives are never reported', (tester) async {
    await pumpApp(tester, const _App());
    await pumpApp(
      tester,
      const _App(initial: [MzSortKey('name', MzSortOrder.descending)]),
    );
    await pumpApp(tester, const _App());
    await tester.pump();
    expect(_changes, isEmpty);
  });

  testWidgets('taps go ascending, descending, none', (tester) async {
    await pumpApp(tester, const _App());
    await _tap(tester, 'name');
    await _tap(tester, 'name');
    await _tap(tester, 'name');
    expect(_changes.map((c) => c.order), [
      MzSortOrder.ascending,
      MzSortOrder.descending,
      null,
    ]);
    expect(_changes.last.keys, isEmpty);
  });

  testWidgets('without triState a tap flips between the two orders', (
    tester,
  ) async {
    await pumpApp(tester, const _App(triState: false));
    await _tap(tester, 'name');
    await _tap(tester, 'name');
    await _tap(tester, 'name');
    expect(_changes.map((c) => c.order), [
      MzSortOrder.ascending,
      MzSortOrder.descending,
      MzSortOrder.ascending,
    ]);
  });

  testWidgets('Shift+tap adds a key; a plain tap sorts by one column', (
    tester,
  ) async {
    await pumpApp(tester, const _App());
    await _tap(tester, 'name');
    await _tap(tester, 'age', shift: true);
    expect(_changes.last.additive, isTrue);
    expect(_changes.last.keys, const [MzSortKey('name'), MzSortKey('age')]);
    // The headers number the keys.
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    await _tap(tester, 'city');
    expect(_changes.last.keys, const [MzSortKey('city')]);
    expect(find.text('1'), findsNothing);
  });

  testWidgets('without multiSort Shift+tap replaces the sort', (tester) async {
    await pumpApp(tester, const _App(multiSort: false));
    await _tap(tester, 'name');
    await _tap(tester, 'age', shift: true);
    expect(_changes.last.additive, isFalse);
    expect(_changes.last.keys, const [MzSortKey('age')]);
  });

  testWidgets('a column canSort refuses reports nothing', (tester) async {
    await pumpApp(tester, _App(canSort: (c) => c.id != 'city'));
    await _tap(tester, 'city');
    expect(_changes, isEmpty);
    await _tap(tester, 'age');
    expect(_changes.single.columnId, 'age');
  });

  testWidgets('the checkbox column header never sorts', (tester) async {
    await pumpApp(tester, const _App(checkboxes: true));
    final header = rowsOf(tester, role: MzTableRowRole.header).single;
    // The checkbox column pins at the start, 40 wide.
    await tester.tapAt(
      header.localToGlobal(Offset(20, header.size.height / 2)),
    );
    await tester.pump(kDoubleTapTimeout);
    expect(_changes, isEmpty);
    expect(shownSelected(tester), isEmpty);
  });

  testWidgets('only sorted columns build a header cell, with the arrow', (
    tester,
  ) async {
    await pumpApp(tester, const _App(initial: [MzSortKey('city')]));
    final cell = tester.widget<MzSortedHeaderCell>(
      find.byType(MzSortedHeaderCell),
    );
    expect(cell.column.id, 'city');
    expect(cell.order, MzSortOrder.ascending);
    expect(cell.index, isNull);
    expect(find.text('City'), findsOneWidget);
    // The other labels stay painted by the header row.
    expect(find.text('Name'), findsNothing);
  });

  testWidgets('a sort builds the header and no data row', (tester) async {
    await pumpApp(tester, const _App());
    final p = await measureFrame(
      tester,
      () => tester.tapAt(_header(tester, 'name')),
      rows: tableRows,
    );
    expect(_changes, hasLength(1));
    // The header row only (the app here does not reorder its rows).
    expect(p.rowBuilds, lessThanOrEqualTo(1));
    expect(p.text, 0);
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('under column groups a band tap sorts nothing', (tester) async {
    await pumpApp(tester, const _App(grouped: true));
    final band = rowsOf(tester, role: MzTableRowRole.band).single;
    await tester.tapAt(band.localToGlobal(Offset(50, band.size.height / 2)));
    await tester.pump(kDoubleTapTimeout);
    expect(_changes, isEmpty);
    // The header row under the band still sorts its column.
    await _tap(tester, 'name');
    expect(_changes.single.columnId, 'name');
  });

  testWidgets('a sorted column tells screen readers its order', (tester) async {
    await withSemantics(tester, () async {
      await pumpApp(tester, const _App(initial: [MzSortKey('age')]));
      SemanticsData header(String label) => find.semantics
          .byPredicate(
            (n) =>
                n.label == label &&
                n.getSemanticsData().hasAction(SemanticsAction.tap),
          )
          .evaluate()
          .single
          .getSemanticsData();
      expect(header('Age').value, 'sorted ascending');
      expect(header('Name').value, isEmpty);
    });
  });

  // Rewritten: legacy moved its keyed rows without a build; a row of the
  // index table reads its index, so the rows whose place changed build
  // again (state kept). What screen readers hear follows the new order.
  testWidgets("the sorted rows' semantics labels and cell hints follow the "
      'new order', (tester) async {
    await withSemantics(tester, () async {
      var keys = const <MzSortKey>[];
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            final rows = [...people];
            if (keys.isNotEmpty) rows.sort((a, b) => a.age.compareTo(b.age));
            return MzTable.builder(
              rowCount: rows.length,
              rowKey: (i) => rows[i].id,
              itemExtent: 30,
              columns: [
                personColumn('age', rows: rows),
                MzColumn(
                  id: 'built',
                  title: 'Built',
                  width: const MzColumnWidth.fixed(100),
                  cellBuilder: (context, cell) =>
                      Text('built ${rows[cell.row].name}'),
                ),
              ],
              sorting: MzTableSorting(
                sortKeys: keys,
                onSort: (change) => setState(() => keys = change.keys),
              ),
            );
          },
        ),
      );
      // The label of the row whose built cell reads [name].
      String? rowOf(String name) {
        for (
          SemanticsNode? node = find.semantics
              .byLabel('built $name')
              .evaluate()
              .single;
          node != null;
          node = node.parent
        ) {
          if (node.label.startsWith('Row ')) return node.label;
        }
        return null;
      }

      final count = people.length;
      expect(rowOf(people.first.name), 'Row 1 of $count');
      final header = rowsOf(tester, role: MzTableRowRole.header).single;
      await tester.tapAt(
        header.localToGlobal(Offset(50, header.size.height / 2)),
      );
      await tester.pump();
      final sorted = [...people]..sort((a, b) => a.age.compareTo(b.age));
      for (var i = 0; i < count; i++) {
        expect(rowOf(sorted[i].name), 'Row ${i + 1} of $count');
      }
      // The painted age cell of the first row now.
      expect(
        find.semantics
            .byLabel('${sorted.first.age}')
            .evaluate()
            .single
            .getSemanticsData()
            .hint,
        'Age, row 1 of $count, column 1 of 2',
      );
    });
  });
}

// ---- sorting/mz_table_sorting_test.dart ----
// MzSortKey is a column and its order, equal by value; mzToggleSortKeys
// gives the keys a tap on a column header makes.

const _a = MzSortKey('a');
const _aDown = MzSortKey('a', MzSortOrder.descending);
const _b = MzSortKey('b');
const _bDown = MzSortKey('b', MzSortOrder.descending);

void _run1() {
  test('a key is equal by column and order', () {
    expect(_a.order, MzSortOrder.ascending);
    expect(const MzSortKey('a'), _a);
    expect(const MzSortKey('a').hashCode, _a.hashCode);
    expect(_a, isNot(_aDown));
    expect(_a, isNot(_b));
    expect(_a.withOrder(MzSortOrder.descending), _aDown);
    expect(_aDown.toString(), 'MzSortKey(a, descending)');
  });

  test('a tap cycles ascending, descending, then none', () {
    var keys = mzToggleSortKeys(const [], 'a');
    expect(keys, [_a]);
    keys = mzToggleSortKeys(keys, 'a');
    expect(keys, [_aDown]);
    keys = mzToggleSortKeys(keys, 'a');
    expect(keys, isEmpty);
    expect(() => keys.add(_a), throwsUnsupportedError);
  });

  test('without tri-state the cycle skips none', () {
    expect(mzToggleSortKeys(const [_aDown], 'a', triState: false), [_a]);
  });

  test('a plain tap makes the column the only key', () {
    expect(mzToggleSortKeys(const [_a, _b], 'b'), [_bDown]);
    expect(mzToggleSortKeys(const [_a], 'b'), [_b]);
  });

  test('an additive tap appends a new column and cycles one in place', () {
    expect(mzToggleSortKeys(const [_a], 'b', additive: true), [_a, _b]);
    expect(mzToggleSortKeys(const [_a, _b], 'a', additive: true), [_aDown, _b]);
    // At the end of its cycle the column leaves the keys.
    expect(mzToggleSortKeys(const [_aDown, _b], 'a', additive: true), [_b]);
  });

  test('without multiple only the first key counts, additive or not', () {
    expect(
      mzToggleSortKeys(const [_a, _b], 'b', additive: true, multiple: false),
      [_b],
    );
    expect(
      mzToggleSortKeys(const [_a, _b], 'a', additive: true, multiple: false),
      [_aDown],
    );
  });

  test('a repeated column keeps its first key', () {
    expect(mzToggleSortKeys(const [_a, _aDown], 'a'), [_aDown]);
    expect(mzToggleSortKeys(const [_a, _b, _aDown], 'b', additive: true), [
      _a,
      _bDown,
    ]);
  });

  test('shownKeys deduplicates repeated columnIds and indexOf matches', () {
    final sorting = MzTableSorting(
      sortKeys: const [_a, _aDown],
      onSort: (_) {},
    );
    expect(sorting.shownKeys, const [_a]);
    expect(sorting.orderOf('a'), MzSortOrder.ascending);
    expect(sorting.indexOf('a'), isNull);
    final multi = MzTableSorting(
      sortKeys: const [_a, _b, _aDown],
      onSort: (_) {},
    );
    expect(multi.shownKeys, const [_a, _b]);
    expect(multi.indexOf('a'), 1);
    expect(multi.indexOf('b'), 2);
    expect(multi.indexOf('c'), isNull);
  });

  test('MzSortChange value equality, hashCode, and toString', () {
    const c1 = MzSortChange(
      columnId: 'a',
      order: MzSortOrder.ascending,
      keys: [_a],
      additive: true,
    );
    const c2 = MzSortChange(
      columnId: 'a',
      order: MzSortOrder.ascending,
      keys: [_a],
      additive: true,
    );
    const c3 = MzSortChange(columnId: 'a', order: null, keys: []);
    expect(c1, c2);
    expect(c1.hashCode, c2.hashCode);
    expect(c1, isNot(c3));
    expect(c1.toString(), contains('additive'));
    expect(c3.toString(), contains('null'));
  });

  test('MzTableSorting debugFillProperties reports fields', () {
    final sorting = MzTableSorting(
      sortKeys: const [_a],
      onSort: (_) {},
      multiSort: false,
      triState: false,
      canSort: (_) => true,
    );
    final desc = sorting.toString();
    expect(desc, contains('sortKeys'));
    expect(desc, contains('has onSort'));
    expect(desc, contains('multiSort: false'));
    expect(desc, contains('triState: false'));
    expect(desc, contains('has canSort'));
  });
}
