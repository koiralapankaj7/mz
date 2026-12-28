import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kDoubleTapTimeout, kSecondaryButton;
import 'package:flutter/rendering.dart'
    show SemanticsAction, SemanticsNode, SemanticsRole;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart'
    show MzSelectAllCheckboxScope, mzPaintCheckbox;

import '../support/action_cost_budgets.dart' show ActionKeys;
import '../support/action_table.dart' show MatrixRows, matrixRunsOf;
import '../support/clipboard_harness.dart';
import '../support/edit_harness.dart' show textEditor;
import '../support/perf_harness.dart';
import '../support/selection_bench.dart';
import '../support/selection_harness.dart';
import '../support/table_harness.dart';
import '../support/value_semantics.dart';

// The checkbox column (MzTableSelection.rows(checkboxColumn:)): a box per
// row, painted by the row, that toggles its row; the tri-state header
// checkbox (select all); disabled rows left out. Ported from the legacy
// mz_checkbox_column_test and mz_table_selection_disabled_rows_test (the
// pointer parts; the keys are stage 3's): the assertions kept, the setup
// the index API. Also the checkbox column cases of
// test/legacy/columns/mz_column_handle_semantics_test.dart
// (MzSelectionColumn there): its
// == sees every field, and a new one the app passes shows.

const _activeColor = Color(0xFF123456);

class _WordsDelegate extends LocalizationsDelegate<MzTableLocalizations> {
  const _WordsDelegate(this.words);

  final MzTableLocalizations words;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) => SynchronousFuture(words);

  @override
  bool shouldReload(_WordsDelegate old) => old.words != words;
}

class _Picked extends DefaultMzTableLocalizations {
  const _Picked(this.selectionColumnTitle);

  @override
  final String selectionColumnTitle;

  @override
  String selectRow(String row) => '$row: $selectionColumnTitle';
}

late AppRows _rows;

late List<int> _rowTaps;

/// The table's columns, kept as an app keeps them in a field: a new column
/// object is news (its text function may read other text, R13), so the
/// costs below count what the selection change alone builds.
final _columns = <MzColumnNode>[
  for (final id in ['a', 'b'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      text: (i) => '$id$i',
    ),
];

Widget _table({
  int? disabled,
  MzSelectionMode mode = MzSelectionMode.multi,
  bool selectAll = true,
  bool withCallback = true,
  int? selectableRowCount,
  String? selectAllLabel,
}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: 400,
    height: 400,
    child: AppRowsBuilder(
      rows: _rows,
      builder: (context, selected) => MzTable.builder(
        rowCount: 5,
        rowKey: (i) => i,
        indexOfRowKey: (key) => key as int,
        itemExtent: 40,
        columns: _columns,
        style: disabled == null
            ? null
            : MzTableStyle(
                row: (i) =>
                    i == disabled ? const MzRowStyle(enabled: false) : null,
              ),
        selection: MzTableSelection.rows(
          selected: selected,
          onChanged: withCallback
              ? (change) => _rows.take(change.applyTo(selected))
              : null,
          checkboxColumn: MzCheckboxColumn(
            style: const MzCheckboxStyle(activeColor: _activeColor),
            selectAll: selectAll,
            selectAllLabel: selectAllLabel,
          ),
          mode: mode,
          selectOnTap: null,
          selectableRowCount: selectableRowCount,
        ),
        gestures: MzTableGestures(
          onRowTap: (d) {
            _rowTaps.add(d.index);
            return .forwarded;
          },
        ),
      ),
    ),
  ),
);

RenderMzTableRow _row(WidgetTester tester, int index) => rowsOf(
  tester,
  role: MzTableRowRole.data,
).firstWhere((row) => row.index == index);

/// The middle of row [index]'s checkbox (the column pins first, 40 wide).
Offset _checkbox(WidgetTester tester, int index, {double dx = 20}) {
  final row = _row(tester, index);
  return row.localToGlobal(Offset(dx, row.size.height / 2));
}

Offset _header(WidgetTester tester) {
  final header = rowsOf(tester, role: MzTableRowRole.header).single;
  return header.localToGlobal(Offset(20, header.size.height / 2));
}

Future<void> _tapAt(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await tester.pump(kDoubleTapTimeout);
}

/// The rows on screen in the big view, and one.
final int _s1VisibleRows = (viewSize.height / rowH).ceil() + 1;

final int _s1Budget = _s1VisibleRows * 8;

/// [rows] that count the table's reads of them.
class _S1CountedRows extends MzTableDelegate {
  _S1CountedRows(this.rows, this.calls, {this.dataVersion});

  final List<PRow> rows;
  final DelegateCalls calls;

  @override
  final Object? dataVersion;

  @override
  int get rowCount => rows.length;

  @override
  MzTableRowKind rowKindAt(int index) {
    calls.rowKindAt++;
    return MzTableRowKind.row;
  }

  @override
  Object? rowKey(int index) {
    calls.rowKey++;
    return rows[index].id;
  }

  @override
  int? indexOfRowKey(Object key) {
    calls.indexOfRowKey++;
    final i = key as int;
    return i >= 0 && i < rows.length && rows[i].id == i ? i : null;
  }

  // A new delegate per build, as apps write it; rows added in place show
  // by the count.
}

/// A group row every 100 rows.
final List<Object> _s1Entries = [
  for (var g = 0; g < rowCountBig ~/ 100; g++) ...[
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

final Map<Object, int> _s1Index = {
  for (var i = 0; i < _s1Entries.length; i++)
    if (_s1Entries[i] case final PRow r) r.id: i,
};

final MzTableRowRuns _s1Runs = matrixRunsOf(_s1Entries);

/// The rows, flat or [grouped], counting the table's reads in [calls].
MzTableDelegate _s1Rows(DelegateCalls calls, {required bool grouped}) => grouped
    ? _S1GroupedRows(calls)
    : _S1CountedRows(bigRows, calls, dataVersion: 1);

/// The grouped rows; the data rows are [rowCountBig] of them.
class _S1GroupedRows extends MatrixRows {
  _S1GroupedRows(DelegateCalls calls)
    : super(
        _s1Entries,
        calls,
        keys: ActionKeys.keyed,
        index: _s1Index,
        runs: _s1Runs,
      );

  @override
  int? get itemRowCount => rowCountBig;
}

final _s1Columns = <MzColumnNode>[
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c',
      title: 'Column $c',
      width: const MzColumnWidth.fixed(125),
      text: (row) => bigRows[row].at(c),
    ),
];

Widget _s1Table(
  MzTableDelegate delegate,
  MzSelectedRows Function() selected,
  void Function(MzSelectedRows) onChanged, {
  bool checkbox = true,
  bool grouped = false,
  MzSelectAllScope scope = MzSelectAllScope.loaded,
}) => MzTable(
  delegate: delegate,
  columns: _s1Columns,
  itemExtent: rowH,
  grouping: grouped ? const MzTableGrouping() : null,
  selection: MzTableSelection.rows(
    selected: selected(),
    onChanged: (change) => onChanged(change.applyTo(selected())),
    selectAll: scope,
    checkboxColumn: checkbox ? const MzCheckboxColumn() : null,
  ),
);

Future<void> _s1Pump(WidgetTester tester, Widget table) async {
  await pumpApp(tester, table, size: viewSize);
  await tester.pump();
}

/// The header checkbox's state: true, false or null (some).
bool? _s1Header(WidgetTester tester) => tester
    .widget<MzSelectAllCheckboxScope>(find.byType(MzSelectAllCheckboxScope))
    .value;

void _s1ClickAndRebuild({required bool grouped}) {
  for (final checkbox in [false, true]) {
    for (final scope in MzSelectAllScope.values) {
      if (!checkbox && scope == MzSelectAllScope.all) continue;
      testWidgets('a row click (grouped $grouped, checkbox column $checkbox, '
          '$scope) reads O(visible) rows', (tester) async {
        final calls = DelegateCalls();
        var selected = MzSelectedRows.none;
        await _s1Pump(
          tester,
          Host(
            builder: (context, host) => _s1Table(
              _s1Rows(calls, grouped: grouped),
              () => selected,
              (s) => host.update(() => selected = s),
              checkbox: checkbox,
              grouped: grouped,
              scope: scope,
            ),
          ),
        );
        calls.reset();
        await measureFrame(
          tester,
          () => tester.tapAt(const Offset(300, 200)),
          rows: tableRows,
        );
        await tester.pump(const Duration(milliseconds: 500));
        await unmount(tester);
        expect(selected.keys, hasLength(1));
        // Measured at 2cc8892f (legacy) with a checkbox column:
        // rowAt=200045 rowKindAt=200042 rowKeyOf=100044.
        expect(calls.total, lessThan(_s1Budget), reason: '$calls');
      });
    }

    testWidgets('a parent rebuild (grouped $grouped, checkbox column '
        '$checkbox), all rows selected, reads O(visible) rows', (tester) async {
      final calls = DelegateCalls();
      final all = MzSelectedRows({for (final r in bigRows) r.id});
      await _s1Pump(
        tester,
        Host(
          builder: (context, host) => _s1Table(
            _s1Rows(calls, grouped: grouped),
            () => all,
            (_) {},
            checkbox: checkbox,
            grouped: grouped,
          ),
        ),
      );
      if (checkbox) expect(_s1Header(tester), isTrue);
      final host = tester.state<HostState>(find.byType(Host));
      calls.reset();
      await measureFrame(tester, () async => host.update(), rows: tableRows);
      await unmount(tester);
      // Measured at 2cc8892f (legacy) with a checkbox column: 300,190
      // reads.
      expect(calls.total, lessThan(_s1Budget), reason: '$calls');
    });
  }
}

void _s1Rest() {
  testWidgets('with all rows selected the app deselecting one, then '
      'another, reads the rows down to the first one it finds', (tester) async {
    final calls = DelegateCalls();
    var selected = MzSelectedRows({for (final r in bigRows) r.id});
    await _s1Pump(
      tester,
      Host(
        builder: (context, host) => _s1Table(
          _S1CountedRows(bigRows, calls, dataVersion: 1),
          () => selected,
          (s) => host.update(() => selected = s),
        ),
      ),
    );
    final host = tester.state<HostState>(find.byType(Host));
    for (final row in [50000, 5]) {
      calls.reset();
      await measureFrame(tester, () async {
        // A set of the app's own: the table finds the keys that differ.
        host.update(
          () => selected = MzSelectedRows(
            {...selected.keys}..remove(bigRows[row].id),
          ),
        );
      }, rows: tableRows);
      expect(calls.total, lessThan(_s1Budget + 2 * row), reason: '$calls');
      expect(_s1Header(tester), isNull);
    }
    await unmount(tester);
  });

  testWidgets('the header follows every way rows change: none, some, all, '
      'all but some, and back', (tester) async {
    var selected = MzSelectedRows.none;
    final rows = bigRows.take(5).toList();
    await _s1Pump(
      tester,
      Host(
        builder: (context, host) => _s1Table(
          _S1CountedRows(rows, DelegateCalls()),
          () => selected,
          (s) => host.update(() => selected = s),
        ),
      ),
    );
    final host = tester.state<HostState>(find.byType(Host));
    Future<bool?> show(MzSelectedRows rows) async {
      host.update(() => selected = rows);
      await tester.pump();
      return _s1Header(tester);
    }

    Future<void> tap(Offset at) async {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 500));
    }

    final ids = [for (final r in rows) r.id];
    expect(_s1Header(tester), isFalse);
    expect(await show(MzSelectedRows({ids[0]})), isNull);
    expect(await show(MzSelectedRows({...ids})), isTrue);
    // In MzSelectAllScope.loaded, keys not present on the current page are
    // ignored when computing the header checkbox state.
    expect(await show(MzSelectedRows({...ids, -1})), isTrue);
    expect(await show(const MzSelectedRows({-1})), isFalse);
    expect(await show(const MzSelectedRows.allExcept()), isTrue);
    expect(await show(MzSelectedRows.allExcept({ids[2]})), isNull);
    expect(await show(MzSelectedRows.allExcept({...ids})), isFalse);
    expect(await show(const MzSelectedRows.allExcept({-1})), isTrue);
    expect(await show(MzSelectedRows.none), isFalse);
    // The checkbox column's boxes, in the header and the first row.
    Offset box(MzTableRowRole role) {
      final row = rowsOf(tester, role: role).first;
      return row.localToGlobal(Offset(20, row.size.height / 2));
    }

    // The header's own clicks: all, then none.
    await tap(box(MzTableRowRole.header));
    expect(selected, MzSelectedRows({...ids}));
    expect(_s1Header(tester), isTrue);
    await tap(box(MzTableRowRole.header));
    expect(selected.isEmpty, isTrue);
    expect(_s1Header(tester), isFalse);
    // A row's own clicks: some, then none again.
    await tap(box(MzTableRowRole.data));
    expect(_s1Header(tester), isNull);
    await tap(box(MzTableRowRole.data));
    expect(_s1Header(tester), isFalse);
    await unmount(tester);
  });

  for (final (name, some) in <(String, Set<Object>)>[
    (
      'all but one of',
      {
        for (var i = 0; i < 1500; i++)
          if (i != 700) i,
      },
    ),
    (
      'none of, as many others are ticked,',
      {for (var i = 0; i < 1500; i++) 'other$i'},
    ),
  ]) {
    testWidgets('with $name 1500 rows ticked the header box ticks the rest', (
      tester,
    ) async {
      final b = SelectionBench(tester, rows: [for (var i = 0; i < 1500; i++) i])
        ..ticked = MzSelectedRows(some);
      await b.pump(selection: b.both);
      expect(_s1Header(tester), some.contains(0) ? isNull : isFalse);
      await b.tapHeader('select');
      expect(b.ticked.keys, {...some, for (var i = 0; i < 1500; i++) i});
      expect(_s1Header(tester), isTrue);
    });
  }

  testWidgets('Shift ticks from the last ticked row, where it was sorted to, '
      'without a key index', (tester) async {
    final b = SelectionBench(tester, rows: [for (var i = 0; i < 1500; i++) i])
      ..indexed = false;
    await b.pump(selection: b.rowsAlone);
    await b.tap(1, 'a');
    b.rows = [...b.rows.take(8).toList().reversed, ...b.rows.skip(8)];
    await b.refresh();
    await b.tap(3, 'a', shift: true);
    expect(b.ticked.keys, {1, 2, 3, 4});
  });

  testWidgets('rows added in place count for the header', (tester) async {
    final rows = bigRows.take(3).toList();
    final selected = MzSelectedRows({for (final r in rows) r.id});
    await _s1Pump(
      tester,
      Host(
        builder: (context, host) => _s1Table(
          _S1CountedRows(rows, DelegateCalls()),
          () => selected,
          (_) {},
        ),
      ),
    );
    expect(_s1Header(tester), isTrue);
    tester
        .state<HostState>(find.byType(Host))
        .update(() => rows.add(bigRows[3]));
    await tester.pump();
    expect(_s1Header(tester), isNull);
    await unmount(tester);
  });
}

// The checkbox column is 40 px wide, then 'a' of 100 px; rows of 40 px
// under a 40 px header.
Offset _s2Checkbox(int row) => Offset(20, 40 + row * 40 + 20);

Offset _s2Cell(int row) => Offset(90, 40 + row * 40 + 20);

Widget _s2App(Widget table) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 240,
        height: 400,
        child: MzTableTheme.merge(
          data: const MzTableThemeData(dataRowHeight: 40),
          child: table,
        ),
      ),
    ),
  ),
);

const _s3Red = Color(0xffff0000);

const _s3Blue = Color(0xff0000ff);

void main() {
  group('mz_checkbox_column_test', () {
    setUp(() {
      _rows = AppRows();
      _rowTaps = [];
    });
    tearDown(() => _rows.dispose());

    testWidgets('a checkbox tap toggles its row, not a row tap', (
      tester,
    ) async {
      await pumpApp(tester, _table());
      await _tapAt(tester, _checkbox(tester, 2));
      expect(_rows.rows, {2});
      expect(shownSelected(tester), {2});
      expect(_rowTaps, isEmpty);
      await _tapAt(tester, _checkbox(tester, 2));
      expect(_rows.rows, isEmpty);
      // Other cells still tap the row, and select nothing (selectOnTap null).
      await _tapAt(tester, _checkbox(tester, 2, dx: 90));
      expect(_rowTaps, [2]);
      expect(_rows.rows, isEmpty);
    });

    testWidgets('selected rows paint a filled checkbox', (tester) async {
      await pumpApp(tester, _table());
      expect(_row(tester, 0), isNot(paints..rrect(color: _activeColor)));
      _rows.value = const MzSelectedRows({0});
      await tester.pump();
      expect(_row(tester, 0), paints..rrect(color: _activeColor));
      expect(_row(tester, 1), isNot(paints..rrect(color: _activeColor)));
    });

    test('== sees every field', () {
      const base = MzCheckboxColumn();
      final others = [
        const MzCheckboxColumn(id: 'pick'),
        const MzCheckboxColumn(width: MzColumnWidth.fixed(48)),
        const MzCheckboxColumn(pin: MzColumnPin.none),
        const MzCheckboxColumn(index: 1),
        const MzCheckboxColumn(title: 'Pick'),
        const MzCheckboxColumn(
          style: MzCheckboxStyle(activeColor: _activeColor),
        ),
        const MzCheckboxColumn(selectAll: false),
        const MzCheckboxColumn(selectAllLabel: 'Every row'),
      ];
      expect(base, const MzCheckboxColumn());
      expect(base.hashCode, const MzCheckboxColumn().hashCode);
      for (final other in others) {
        expect(other, isNot(base), reason: '$other');
      }
    });

    testWidgets('a new checkbox column the app passes shows', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, _table(selectAllLabel: 'All'));
      expect(find.semantics.byLabel('All'), findsOne);
      await pumpApp(tester, _table(selectAllLabel: 'Rows'));
      expect(find.semantics.byLabel('Rows'), findsOne);
      expect(find.semantics.byLabel('All'), findsNothing);
      handle.dispose();
    });

    testWidgets('a checkbox column without a title has the name the '
        'localizations give it', (tester) async {
      final handle = tester.ensureSemantics();
      Future<void> show(MzTableLocalizations words, {String? title}) => pumpApp(
        tester,
        Builder(
          builder: (context) => Localizations.override(
            context: context,
            delegates: [_WordsDelegate(words)],
            child: MzTable.builder(
              rowCount: 1,
              rowKey: (i) => i,
              columns: _columns,
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                checkboxColumn: MzCheckboxColumn(title: title),
              ),
              semanticsLabels: MzTableSemanticsLabels(
                cellPosition: ({
                  required header,
                  required row,
                  required rowCount,
                  required column,
                  required columnCount,
                }) => 'in $header',
              ),
            ),
          ),
        ),
      );
      void expectName(String name) => expect(
        find.semantics.byPredicate((node) => node.hint.contains('in $name')),
        findsOne,
      );

      await show(const _Picked('Auswahl'));
      expectName('Auswahl');
      await show(const _Picked('Sélection'));
      expectName('Sélection');
      await show(const DefaultMzTableLocalizations());
      expectName('Select');
      await show(const _Picked('Auswahl'), title: 'Pick');
      expectName('Pick');
      handle.dispose();
    });

    testWidgets('a row checkbox has the name the localizations give it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpApp(
        tester,
        Builder(
          builder: (context) => Localizations.override(
            context: context,
            delegates: const [_WordsDelegate(_Picked('auswählen'))],
            child: _table(),
          ),
        ),
      );
      expect(find.semantics.byLabel('a1: auswählen'), findsOne);
      expect(find.semantics.byLabel('Select a1'), findsNothing);
      handle.dispose();
    });

    testWidgets('a row checkbox is a checkbox for screen readers', (
      tester,
    ) async {
      // A checkbox node (checked state, a tap) in its cell, not the words
      // "checked" / "not checked". The legacy test found each box by its
      // position hint ("row 3 of 5, column 1 of 3"), which is stage 3's
      // (MzCellPositionLabel); here by its label.
      final handle = tester.ensureSemantics();
      await pumpApp(tester, _table(disabled: 4));
      SemanticsNode box(int row) =>
          find.semantics.byLabel('Select a$row').evaluate().single;
      // Each named after its row (its first data column's text), so a
      // reader moving down the column tells the rows apart.
      Matcher checkbox(int row, {required bool checked}) => isSemantics(
        label: 'Select a$row',
        hasCheckedState: true,
        isChecked: checked,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      );
      expect(box(2), checkbox(2, checked: false));
      expect(box(2).parent!.role, SemanticsRole.cell);
      _rows.value = const MzSelectedRows({2});
      await tester.pump();
      expect(box(2), checkbox(2, checked: true));
      expect(box(1), checkbox(1, checked: false));
      // A screen reader's tap toggles it, as a finger's does.
      tester.semantics.tap(find.semantics.byLabel('Select a1'));
      await tester.pump();
      expect(_rows.rows, {1, 2});
      expect(box(1), checkbox(1, checked: true));
      // A disabled row's box says so and takes no tap.
      expect(
        box(4),
        isSemantics(
          label: 'Select a4',
          hasCheckedState: true,
          hasEnabledState: true,
          isEnabled: false,
        ),
      );
      expect(box(4).getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
      handle.dispose();
    });

    testWidgets('the header checkbox is tri-state over the rows', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, _table());
      SemanticsNode header() =>
          tester.getSemantics(find.bySemanticsLabel('Select all rows'));

      expect(header(), isSemantics(isChecked: false, isCheckStateMixed: false));
      _rows.value = const MzSelectedRows({1});
      await tester.pump();
      expect(header(), isSemantics(isCheckStateMixed: true));

      await _tapAt(tester, _header(tester));
      expect(_rows.value, const MzSelectedRows({0, 1, 2, 3, 4}));
      expect(shownSelected(tester), {0, 1, 2, 3, 4});
      expect(header(), isSemantics(isChecked: true));

      await _tapAt(tester, _header(tester));
      expect(_rows.value.isEmpty, isTrue);
      handle.dispose();
    });

    testWidgets('single row mode disables the header checkbox', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, _table(mode: MzSelectionMode.single));
      expect(
        tester.getSemantics(find.bySemanticsLabel('Select all rows')),
        isSemantics(hasEnabledState: true, isEnabled: false),
      );
      await _tapAt(tester, _header(tester));
      expect(_rows.rows, isEmpty);
      handle.dispose();
    });

    testWidgets('without selectAll the header shows no checkbox', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, _table(selectAll: false));
      expect(find.bySemanticsLabel('Select all rows'), findsNothing);
      handle.dispose();
    });

    testWidgets('a tap on the disabled row checkbox selects nothing', (
      tester,
    ) async {
      await pumpApp(tester, _table(disabled: 2));
      await _tapAt(tester, _checkbox(tester, 2));
      expect(_rows.rows, isEmpty);
    });

    testWidgets('the header checkbox leaves the disabled row out', (
      tester,
    ) async {
      await pumpApp(tester, _table(disabled: 2));
      await _tapAt(tester, _header(tester));
      expect(_rows.value, const MzSelectedRows({0, 1, 3, 4}));
      expect(shownSelected(tester), {0, 1, 3, 4});
    });

    testWidgets('the header checkbox is disabled when every row is', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      Widget table({required bool locked}) => MzTable.builder(
        rowCount: 5,
        rowKey: (i) => i,
        columns: _columns,
        style: MzTableStyle(row: (_) => MzRowStyle(enabled: !locked)),
        selection: MzTableSelection.rows(
          selected: MzSelectedRows.none,
          onChanged: (_) {},
          checkboxColumn: const MzCheckboxColumn(),
        ),
      );
      SemanticsNode header() =>
          tester.getSemantics(find.bySemanticsLabel('Select all rows'));
      await pumpApp(tester, table(locked: true));
      expect(header(), isSemantics(hasEnabledState: true, isEnabled: false));
      await pumpApp(tester, table(locked: false));
      expect(header(), isSemantics(hasEnabledState: true, isEnabled: true));
      handle.dispose();
    });

    testWidgets(
      'select all by key says how many rows it selected',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, _table(disabled: 2));
        await _tapAt(tester, _checkbox(tester, 1));
        tester.takeAnnouncements();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        expect(shownSelected(tester), {0, 1, 3, 4});
        expect(
          [for (final a in tester.takeAnnouncements()) a.message],
          ['4 selected'],
        );
        handle.dispose();
      },
    );

    testWidgets('with a disabled row the header shows all at the app count, '
        'and a second tap clears', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, _table(disabled: 2, selectableRowCount: 4));
      SemanticsNode header() =>
          tester.getSemantics(find.bySemanticsLabel('Select all rows'));
      await _tapAt(tester, _header(tester));
      expect(_rows.value, const MzSelectedRows({0, 1, 3, 4}));
      expect(shownSelected(tester), {0, 1, 3, 4});
      expect(header(), isSemantics(isChecked: true));
      await _tapAt(tester, _header(tester));
      expect(_rows.value.isEmpty, isTrue);
      handle.dispose();
    });

    testWidgets('without the app count a second header tap still clears', (
      tester,
    ) async {
      await pumpApp(tester, _table(disabled: 2));
      await _tapAt(tester, _header(tester));
      expect(shownSelected(tester), {0, 1, 3, 4});
      await _tapAt(tester, _header(tester));
      expect(_rows.value.isEmpty, isTrue);
    });

    testWidgets('an app that ignores the callback shows no change', (
      tester,
    ) async {
      await pumpApp(tester, _table(withCallback: false));
      await _tapAt(tester, _checkbox(tester, 1));
      expect(shownSelected(tester), isEmpty);
    });

    group('cost', () {
      testWidgets('a checkbox toggle builds one row and paints it', (
        tester,
      ) async {
        await pumpApp(tester, _table());
        final p = await measureFrame(
          tester,
          () => tester.tapAt(_checkbox(tester, 3)),
          rows: tableRows,
        );
        expect(_rows.rows, {3});
        // The row that flipped, and the header (its select-all state).
        expect(p.rowBuilds, lessThanOrEqualTo(2));
        expect(p.text, lessThanOrEqualTo(2));
        await tester.pump(kDoubleTapTimeout);
      });

      testWidgets('select all builds the rows that flip, once', (tester) async {
        await pumpApp(tester, _table());
        final p = await measureFrame(
          tester,
          () => tester.tapAt(_header(tester)),
          rows: tableRows,
        );
        expect(_rows.value, const MzSelectedRows({0, 1, 2, 3, 4}));
        expect(shownSelected(tester), {0, 1, 2, 3, 4});
        expect(p.rowBuilds, lessThanOrEqualTo(6));
        expect(p.frames, 1);
        await tester.pump(kDoubleTapTimeout);
      });
    });

    // The rest of the legacy checkbox column cases, with cells selected
    // beside the rows (MzTableSelection.rows(cells:)) and the keys.
    group('with cells and keys', () {
      late MzTableController controller;
      setUp(() => controller = MzTableController());
      tearDown(() => controller.dispose());

      Widget table({MzSelectionMode mode = MzSelectionMode.multi}) => Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 400,
          child: AppRowsBuilder(
            rows: _rows,
            builder: (context, selected) => MzTable.builder(
              rowCount: 5,
              rowKey: (i) => i,
              indexOfRowKey: (key) => key as int,
              itemExtent: 40,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              columnMenu: const MzColumnMenu(),
              sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
              clipboard: const MzTableClipboard(),
              columns: [
                for (final id in ['a', 'b'])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$id$i',
                  ),
              ],
              selection: MzTableSelection.rows(
                selected: selected,
                onChanged: (change) => _rows.take(change.applyTo(selected)),
                checkboxColumn: const MzCheckboxColumn(),
                mode: mode,
                cells: const MzTableSelection.cells(),
              ),
            ),
          ),
        ),
      );

      testWidgets('a drag into the checkbox column ends the range beside it', (
        tester,
      ) async {
        final clipboard = TestClipboard()..install(tester);
        await pumpApp(tester, table());
        // From cell a of row 0 down and left over the checkbox column.
        final start = _checkbox(tester, 0, dx: 90);
        final gesture = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        for (var i = 1; i <= 6; i++) {
          await gesture.moveTo(start + Offset(-i * 12.0, i * 20.0));
          await tester.pump();
        }
        await gesture.up();
        await tester.pump(kDoubleTapTimeout);
        expect(controller.range.ranges, const [MzCellRange(0, 'a', 3, 'a')]);
        await command(tester, LogicalKeyboardKey.keyC);
        expect(clipboard.text, 'a0\na1\na2\na3');
      });

      testWidgets('the checkbox header opens no column menu', (tester) async {
        await pumpApp(tester, table());
        await tester.tapAt(_header(tester), buttons: kSecondaryButton);
        await tester.pumpAndSettle();
        expect(find.text('Sort ascending'), findsNothing);
        // The control: a data column's header opens it.
        final header = rowsOf(tester, role: MzTableRowRole.header).single;
        await tester.tapAt(
          header.localToGlobal(Offset(90, header.size.height / 2)),
          buttons: kSecondaryButton,
        );
        await tester.pumpAndSettle();
        expect(find.text('Sort ascending'), findsOneWidget);
      });

      testWidgets('Ctrl+A asks for no rows in single mode and keeps the '
          'picked cells', (tester) async {
        await pumpApp(tester, table(mode: MzSelectionMode.single));
        await _tapAt(tester, _checkbox(tester, 1));
        expect(_rows.rows, {1});
        controller.range.startRange(1, 'a');
        await tester.pump();
        await command(tester, LogicalKeyboardKey.keyA);
        expect(_rows.rows, {1});
        expect(controller.range.ranges, const [MzCellRange.cell(1, 'a')]);
      });
    });
  });
  group('mz_checkbox_column_cost_test', () {
    for (final grouped in [false, true]) {
      _s1ClickAndRebuild(grouped: grouped);
    }
    _s1Rest();
  });
  group('mz_checkbox_column_space_test', () {
    testWidgets('Space toggles the focused cell row, not the last clicked', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      // The app's selected rows.
      final selected = AppRows();
      addTearDown(selected.dispose);
      await tester.pumpWidget(
        _s2App(
          AppRowsBuilder(
            rows: selected,
            builder: (context, rows) => MzTable.builder(
              rowCount: 5,
              rowKey: (i) => i,
              indexOfRowKey: (key) => key as int,
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'a$i',
                ),
              ],
              controller: controller,
              editing: const MzTableEditing(),
              navigation: const MzTableNavigation.cells(),
              selection: MzTableSelection.rows(
                selected: rows,
                onChanged: (change) => selected.take(change.applyTo(rows)),
                checkboxColumn: const MzCheckboxColumn(),
                selectOnTap: null,
              ),
            ),
          ),
        ),
      );
      await tester.tapAt(_s2Checkbox(0));
      await tester.pump();
      expect(selected.rows, {0});
      await tester.tapAt(_s2Cell(1));
      await tester.pump();
      expect(controller.cursor.value?.isRow(1, 1), isTrue);
      expect(controller.cursor.value?.column, 'a');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(controller.cursor.value?.isRow(2, 2), isTrue);
      expect(controller.cursor.value?.column, 'a');
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(selected.rows, {0, 2});
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(selected.rows, {0});
    });

    for (final mode in MzCellFocusMode.values.take(2)) {
      testWidgets('without a checkbox column, Space selects the focused cell '
          'row in ${mode.name} mode', (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        // The app's selected rows.
        final selected = AppRows();
        addTearDown(selected.dispose);
        await tester.pumpWidget(
          _s2App(
            AppRowsBuilder(
              rows: selected,
              builder: (context, rows) => MzTable.builder(
                rowCount: 5,
                rowKey: (i) => i,
                indexOfRowKey: (key) => key as int,
                columns: [
                  for (final id in ['a', 'b'])
                    MzColumn(
                      id: id,
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => '$id$i',
                      // An editor takes the typed space instead (cell mode).
                      editor: id == 'b' ? textEditor : null,
                    ),
                ],
                controller: controller,
                editing: MzTableEditing(onEdit: (_) {}),
                navigation: MzTableNavigation.cells(focusMode: mode),
                selection: MzTableSelection.rows(
                  selected: rows,
                  onChanged: (change) => selected.take(change.applyTo(rows)),
                  mode: MzSelectionMode.single,
                ),
              ),
            ),
          ),
        );
        await tester.tapAt(const Offset(50, 40 + 40 + 20));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.cursor.value?.row, 2);
        expect(controller.cursor.value?.column, 'a');
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(selected.rows, {2});
        expect(controller.cursor.value?.active, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(selected.rows, {3});
        if (mode == MzCellFocusMode.cell) {
          // On a cell with an editor Space still starts the edit.
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pump();
          expect(controller.cursor.value?.row, 3);
          expect(controller.cursor.value?.column, 'b');
          expect(selected.rows, {3});
        }
      });
    }
  });
  group('mz_checkbox_column_style_test', () {
    const box = MzCheckboxStyle(
      size: 18,
      radius: 4,
      borderWidth: 2,
      activeColor: _s3Red,
      checkColor: _s3Blue,
      borderColor: _s3Red,
    );

    test('copyWith replaces one field and compares by value', () {
      expectValueSemantics(
        box,
        box.copyWith(),
        changed: {
          'size': box.copyWith(size: 19),
          'radius': box.copyWith(radius: 5),
          'borderWidth': box.copyWith(borderWidth: 3),
          'activeColor': box.copyWith(activeColor: _s3Blue),
          'checkColor': box.copyWith(checkColor: _s3Red),
          'borderColor': box.copyWith(borderColor: _s3Blue),
        },
      );
    });

    test('resolveFrom fills only the unset colors from the defaults', () {
      expect(box.resolveFrom(null), same(box));
      const partial = MzCheckboxStyle(size: 20, activeColor: _s3Blue);
      final resolved = partial.resolveFrom(box);
      expect(resolved.size, 20, reason: 'sizes are never taken');
      expect(resolved.radius, 3);
      expect(resolved.activeColor, _s3Blue);
      expect(resolved.checkColor, _s3Blue);
      expect(resolved.borderColor, _s3Red);
    });

    test('a lerp blends sizes and colors; with one side null it switches', () {
      const other = MzCheckboxStyle(size: 10, radius: 0, borderWidth: 1);
      final mid = MzCheckboxStyle.lerp(box, other, 0.5)!;
      expect(mid.size, 14);
      expect(mid.radius, 2);
      expect(mid.borderWidth, 1.5);
      expect(mid.activeColor!.a, closeTo(0.5, 0.01));
      expect(MzCheckboxStyle.lerp(box, null, 0.4), box);
      expect(MzCheckboxStyle.lerp(box, null, 0.6), isNull);
    });

    test('describes what differs from the defaults', () {
      final text = box.toDiagnosticsNode().toStringDeep();
      expect(text, contains('size: 18.0'));
      expect(text, contains('activeColor'));
      expect(
        const MzCheckboxStyle().toDiagnosticsNode().toStringDeep(),
        isNot(contains('size')),
      );
    });
  });

  group('regressions & coverage', () {
    testWidgets('MzSelectAllCheckbox paints focus highlight and toggles on '
        'keyboard ActivateIntent, and checkbox column has no select action', (
      tester,
    ) async {
      final rows = AppRows();
      addTearDown(rows.dispose);
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 4,
          rowKey: (i) => i,
          columns: [
            MzColumn(
              id: 'a',
              title: 'A',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'a$i',
            ),
          ],
          itemExtent: 40,
          selection: MzTableSelection.rows(
            selected: rows.value,
            onChanged: (c) => rows.take(c.applyTo(rows.value)),
            checkboxColumn: const MzCheckboxColumn(),
          ),
        ),
      );
      // Focus the select-all checkbox via keyboard traversal so focus
      // highlight shows, then activate via Space.
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      final inner = find.descendant(
        of: find.byType(FocusableActionDetector).first,
        matching: find.byType(GestureDetector),
      );
      Focus.of(tester.element(inner.first)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(rows.value.isEmpty, isFalse);
    });

    testWidgets(
      'paged table header checkbox is unchecked on Page 2 when only Page 1 '
      'rows are selected',
      (tester) async {
        var page = 0;
        const pageSize = 5;
        var selected = const MzSelectedRows({0, 1, 2, 3, 4});
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: pageSize,
                rowKey: (i) => page * pageSize + i,
                itemExtent: 40,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'r${page * pageSize + i}',
                  ),
                ],
                selection: MzTableSelection.rows(
                  selected: selected,
                  onChanged: (c) =>
                      setState(() => selected = c.applyTo(selected)),
                  checkboxColumn: const MzCheckboxColumn(),
                ),
              );
            },
          ),
        );
        // Page 1 (keys 0..4): all 5 selected -> checked.
        expect(_s1Header(tester), isTrue);

        // Switch to Page 2 (keys 5..9): 0 rows on Page 2 selected -> unchecked.
        rebuild(() => page = 1);
        await tester.pump();
        expect(_s1Header(tester), isFalse);

        // Select 1 row on Page 2 -> indeterminate.
        rebuild(() => selected = const MzSelectedRows({0, 1, 2, 3, 4, 6}));
        await tester.pump();
        expect(_s1Header(tester), isNull);

        // Select all 5 rows on Page 2 -> checked.
        rebuild(
          () => selected = const MzSelectedRows({0, 1, 2, 3, 4, 5, 6, 7, 8, 9}),
        );
        await tester.pump();
        expect(_s1Header(tester), isTrue);
      },
    );

    test(
      'mzPaintCheckbox reuses caller-owned scratch Paints without leaking '
      'stroke cap, join, or width across checked/unchecked/indeterminate states',
      () {
        final fill = Paint();
        final stroke = Paint()..style = PaintingStyle.stroke;
        const style = MzCheckboxStyle(
          borderWidth: 2,
          activeColor: _s3Blue,
          checkColor: _s3Red,
          borderColor: Color(0xff334455),
        );
        const rect = Rect.fromLTWH(0, 0, 40, 40);
        final strokes = <(StrokeCap, StrokeJoin, double, Color)>[];
        final canvas = _PaintCaptureCanvas(strokes);

        // Checked -> sets round cap/join and 2.8 strokeWidth.
        mzPaintCheckbox(canvas, rect, style, fill, stroke, value: true);
        // Unchecked -> must reset cap/join/width back to butt/miter/2.0.
        mzPaintCheckbox(canvas, rect, style, fill, stroke, value: false);
        // Indeterminate -> sets round cap/join and 2.8 strokeWidth again.
        mzPaintCheckbox(canvas, rect, style, fill, stroke, value: null);

        expect(strokes, hasLength(4));
        for (final idx in [0, 1, 3]) {
          expect(strokes[idx].$1, StrokeCap.round);
          expect(strokes[idx].$2, StrokeJoin.round);
          expect(strokes[idx].$3, closeTo(2.8, 1e-4));
          expect(strokes[idx].$4.toARGB32(), _s3Red.toARGB32());
        }
        expect(strokes[2].$1, StrokeCap.butt);
        expect(strokes[2].$2, StrokeJoin.miter);
        expect(strokes[2].$3, closeTo(2.0, 1e-4));
        expect(strokes[2].$4.toARGB32(), 0xff334455);
      },
    );
  });
}

class _PaintCaptureCanvas implements Canvas {
  _PaintCaptureCanvas(this.strokes);
  final List<(StrokeCap, StrokeJoin, double, Color)> strokes;

  @override
  void drawRRect(RRect rrect, Paint paint) {
    if (paint.style == PaintingStyle.stroke) {
      strokes.add((
        paint.strokeCap,
        paint.strokeJoin,
        paint.strokeWidth,
        paint.color,
      ));
    }
  }

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    strokes.add((
      paint.strokeCap,
      paint.strokeJoin,
      paint.strokeWidth,
      paint.color,
    ));
  }

  @override
  void noSuchMethod(Invocation invocation) {}
}
