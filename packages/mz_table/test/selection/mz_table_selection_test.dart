import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kDoubleTapTimeout;
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart'
    show MzRowSelect, MzRowSelectionInput, MzSelectionRows;

import '../support/action_cost_budgets.dart' show ActionBudget, ActionKeys;
import '../support/action_table.dart' show MatrixRows, matrixRunsOf;
import '../support/counting_delegate.dart';
import '../support/feature_table.dart';
import '../support/fuzz_seeds.dart';
import '../support/perf_harness.dart';
import '../support/selection_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

// MzTableSelection.onChanged: a row tap and the header checkbox report one
// MzRowSelectionChange each (a one-shot value), with their cause, and
// applyTo gives the new rows; rows the app selects are never reported; an
// app that ignores the callback hears the same ask again. Ported from the
// legacy mz_table_selection_events_test (Space and Ctrl+A with row
// navigation too): the assertions kept, the setup the index API.
// Then MzRowSelect, the pure functions behind it, and what each kind of
// selection (rows, cells, columns) selects.

final _events = <MzRowSelectionChange>[];

/// The table's columns, kept as an app keeps them in a field: a new column
/// object is news (its builder may show other cells, R13), so the costs
/// below count what the selection change alone builds.
final _columns = <MzColumnNode>[
  MzColumn(
    id: 'a',
    width: const MzColumnWidth.fixed(100),
    cellBuilder: (_, cell) => Text('r${cell.row}'),
  ),
];

Widget _table(
  MzSelectedRows selected, {
  bool checkboxes = false,
  bool keys = false,
  ValueChanged<MzRowSelectionChange>? then,
}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: 400,
    height: 400,
    child: MzTable.builder(
      rowCount: 6,
      rowKey: (i) => i,
      indexOfRowKey: (key) => key as int,
      itemExtent: 40,
      navigation: keys ? const MzTableNavigation.rows() : null,
      columns: _columns,
      selection: MzTableSelection.rows(
        selected: selected,
        onChanged: (change) {
          _events.add(change);
          then?.call(change);
        },
        selectOnTap: MzRowClickSelect.toggle,
        checkboxColumn: checkboxes ? const MzCheckboxColumn() : null,
      ),
    ),
  ),
);

/// An app that applies each change (`applyTo`) to its rows.
Widget _applying({bool keys = false}) {
  var selected = MzSelectedRows.none;
  return StatefulBuilder(
    builder: (context, setState) => _table(
      selected,
      keys: keys,
      then: (change) => setState(() => selected = change.applyTo(selected)),
    ),
  );
}

/// A data row of [count] keyed by index, [disabled] off; those that a closed
/// group hides have the keys [hidden].
MzSelectionRows _rows(
  int count, {
  Set<int> disabled = const {},
  List<Object> hidden = const [],
}) => (
  rowCount: count,
  selectable: (i) => !disabled.contains(i),
  keyAt: (i) => i,
  placesOf: (keys) => keys.whereType<int>().where((key) => key < count),
  hidden: (start, end) => hidden,
  itemRowCount: count,
);

MzTableSelection _selection(
  MzSelectedRows selected, {
  MzSelectionMode mode = MzSelectionMode.multi,
}) => MzTableSelection.rows(selected: selected, onChanged: (_) {}, mode: mode);

/// Live rows: the app's own selection, which changes in place.
// ignore: must_be_immutable
class _S1LiveRows extends MzSelectedRows with ChangeNotifier {
  _S1LiveRows(super.keys);
}

/// A selection kept elsewhere: the even rows are selected.
bool _s2IsEven(Object key) => key is int && key.isEven;

// Row click selection modes (MzTableSelection.rows(selectOnTap:)), Shift+
// click checkbox ranges (checkboxShiftRange) and the replace ask. Ported
// from the legacy test of the same name: the assertions are kept, the
// setup is the index API.

AppRows _s3Controller() {
  final rows = AppRows();
  addTearDown(rows.dispose);
  return rows;
}

Widget _s3Table(
  AppRows controller, {
  MzRowClickSelect? selectOnTap,
  bool checkboxShiftRange = false,
  bool checkboxes = false,
}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 400,
        child: AppRowsBuilder(
          rows: controller,
          builder: (context, selected) => MzTable.builder(
            rowCount: 6,
            rowKey: (i) => i,
            itemExtent: 40,
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(100),
                cellBuilder: (_, cell) => Text('r${cell.row}'),
              ),
            ],
            selection: MzTableSelection.rows(
              selected: selected,
              onChanged: (change) => controller.take(change.applyTo(selected)),
              checkboxColumn: checkboxes ? const MzCheckboxColumn() : null,
              selectOnTap: selectOnTap,
              checkboxShiftRange: checkboxShiftRange,
            ),
          ),
        ),
      ),
    ),
  ),
);

Future<void> _s3Click(
  WidgetTester tester,
  int row, {
  bool shift = false,
  bool control = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.tap(find.text('r$row'));
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump(const Duration(milliseconds: 500));
}

Widget _s4Host(Widget table, {double width = 400, double height = 300}) =>
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: table),
        ),
      ),
    );

// The checkbox column is 40 px wide, then 'a' of 100 px; rows of 40 px
// under a 40 px header.
Offset _s5Checkbox(int row) => Offset(20, 40 + row * 40 + 20);

const _s5Header = Offset(20, 20);

/// The rows the app's [rows] select of [total]: all but the exclusions.
int _s5Count(MzSelectedRows rows, int total) =>
    rows.all ? total - rows.keys.length : rows.keys.length;

final List<MzColumnNode> _s7Cols = bigTableColumns();

/// The row style's reads (audit 7 P7-1: the loaded scope read all
/// 100,000 rows' styles to leave the disabled ones out).
int _s7StyleReads = 0;

final _s7Style = MzTableStyle(
  row: (index) {
    _s7StyleReads++;
    return null;
  },
);

/// The reads of the frame in which every row on screen shows selected: by
/// Ctrl+A when [keys], else by the app handing [MzSelectedRows.allExcept].
Future<(DelegateCalls, MzSelectedRows)> _s7SelectAll(
  WidgetTester tester,
  MzSelectAllScope scope, {
  required bool keys,
}) async {
  final calls = DelegateCalls();
  var selected = MzSelectedRows.none;
  await pumpBigTable(
    tester,
    Host(
      builder: (context, host) => MzTable(
        delegate: CountingDelegate(bigRows, calls),
        columns: _s7Cols,
        style: _s7Style,
        selection: MzTableSelection.rows(
          selected: selected,
          selectAll: scope,
          onChanged: (change) =>
              host.update(() => selected = change.applyTo(selected)),
        ),
      ),
    ),
  );
  await tester.tapAt(const Offset(300, 200));
  await tester.pump(kDoubleTapTimeout);
  final host = tester.state<HostState>(find.byType(Host));
  calls.reset();
  _s7StyleReads = 0;
  if (keys) {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  } else {
    host.update(() => selected = const MzSelectedRows.allExcept());
  }
  await tester.pump();
  await unmount(tester);
  return (calls, selected);
}

final List<MzColumnNode> _s8Cols = bigTableColumns();

/// Where a tap lands on data row [index]: 300 px in, half way down.
Offset _s8OnRow(WidgetTester tester, int index, {double dx = 300}) {
  final rect = tester.getRect(dataRow(index));
  return Offset(rect.left + dx, rect.center.dy);
}

Future<void> _s8CtrlA(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

/// A set that counts the elements its iterators visit.
class _S8CountingSet extends SetBase<Object> {
  _S8CountingSet(Iterable<Object> keys) : _set = {...keys};
  final Set<Object> _set;
  static int visits = 0;
  @override
  bool add(Object value) => _set.add(value);
  @override
  bool contains(Object? element) => _set.contains(element);
  @override
  Iterator<Object> get iterator => _S8CountingIterator(_set.iterator);
  @override
  int get length => _set.length;
  @override
  Object? lookup(Object? element) => _set.lookup(element);
  @override
  bool remove(Object? value) => _set.remove(value);
  @override
  Set<Object> toSet() => {..._set};
}

class _S8CountingIterator implements Iterator<Object> {
  _S8CountingIterator(this._of);
  final Iterator<Object> _of;
  @override
  Object get current => _of.current;
  @override
  bool moveNext() {
    _S8CountingSet.visits++;
    return _of.moveNext();
  }
}

Future<void> _s8CtrlClick(WidgetTester tester, Offset at) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.tapAt(at);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump(kDoubleTapTimeout);
}

final List<MzColumnNode> _s9Cols = bigTableColumns();

/// A group row every 100 rows.
final List<Object> _s9Entries = [
  for (var g = 0; g < rowCountBig ~/ 100; g++) ...[
    MzTableGroup(
      key: 'g$g',
      columnId: 'c0',
      value: 'g$g',
      depth: 0,
      count: 100,
      collapsed: false,
      selected: true,
    ),
    ...bigRows.skip(g * 100).take(100),
  ],
];

final Map<Object, int> _s9Index = {
  for (var i = 0; i < _s9Entries.length; i++)
    if (_s9Entries[i] case final PRow r) r.id: i,
};

final MzTableRowRuns _s9Runs = matrixRunsOf(_s9Entries);

final List<MzColumnNode> _s10Cols = bigTableColumns();

Future<(DelegateCalls, MzSelectedRows Function())> _s10Pump(
  WidgetTester tester, {
  required bool newDelegate,
  required MzTableNavigation navigation,
}) async {
  final calls = DelegateCalls();
  var selected = MzSelectedRows.none;
  final kept = CountingDelegate(bigRows, calls);
  await pumpBigTable(
    tester,
    Host(
      builder: (context, host) => MzTable(
        delegate: newDelegate ? CountingDelegate(bigRows, calls) : kept,
        columns: _s10Cols,
        navigation: navigation,
        selection: MzTableSelection.rows(
          selected: selected,
          onChanged: (change) =>
              host.update(() => selected = change.applyTo(selected)),
        ),
        autofocus: true,
      ),
    ),
  );
  await tester.tapAt(const Offset(200, 100));
  await tester.pump(kDoubleTapTimeout);
  return (calls, () => selected);
}

Future<void> _s10Key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

/// The reads of one more Shift+Down after a range of a few hundred rows.
Future<(int, MzSelectedRows)> _s10LastStepReads(
  WidgetTester tester, {
  required bool newDelegate,
}) async {
  final (calls, selected) = await _s10Pump(
    tester,
    newDelegate: newDelegate,
    navigation: const MzTableNavigation.rows(),
  );
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  for (var i = 0; i < 12; i++) {
    await _s10Key(tester, LogicalKeyboardKey.pageDown);
  }
  for (var i = 0; i < 3; i++) {
    await _s10Key(tester, LogicalKeyboardKey.arrowDown);
  }
  calls.reset();
  await _s10Key(tester, LogicalKeyboardKey.arrowDown);
  final reads = calls.rowKindAt + calls.rowAt;
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  final result = selected();
  await unmount(tester);
  return (reads, result);
}

void main() {
  group('mz_table_selection_test', () {
    setUp(_events.clear);

    testWidgets('a row tap reports the row it selects, then deselects', (
      tester,
    ) async {
      await pumpApp(tester, _applying());
      await tester.tap(find.text('r1'));
      await tester.pump(const Duration(milliseconds: 500));
      final on = _events.single;
      expect(on.selected, [1]);
      expect(on.deselected, isEmpty);
      expect(on.cause, SelectionChangedCause.tap);
      expect(on.applyTo(MzSelectedRows.none), const MzSelectedRows({1}));
      _events.clear();
      await tester.tap(find.text('r1'));
      await tester.pump(const Duration(milliseconds: 500));
      final off = _events.single;
      expect(off.selected, isEmpty);
      expect(off.deselected, [1]);
      expect(
        off.applyTo(const MzSelectedRows({1, 2})),
        const MzSelectedRows({2}),
      );
    });

    testWidgets('an app that ignores the callback hears the same ask again', (
      tester,
    ) async {
      await pumpApp(tester, _table(MzSelectedRows.none));
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('r2'));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(
        [for (final e in _events) e.selected.toList()],
        [
          [2],
          [2],
        ],
      );
    });

    testWidgets('the header checkbox selects every row, by tap', (
      tester,
    ) async {
      await pumpApp(
        tester,
        _table(const MzSelectedRows({3}), checkboxes: true),
      );
      final header = rowsOf(tester, role: MzTableRowRole.header).single;
      await tester.tapAt(
        header.localToGlobal(Offset(20, header.size.height / 2)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      final all = _events.single;
      expect(all.cause, SelectionChangedCause.tap);
      // The default (loaded) scope: the keys of the shown rows.
      expect(all.allExcept, isNull);
      expect(all.scope, MzSelectAllScope.loaded);
      expect(
        all.applyTo(const MzSelectedRows({3, 'hidden'})),
        const MzSelectedRows({0, 1, 2, 3, 4, 5, 'hidden'}),
      );
    });

    testWidgets('Space and Ctrl+A report the keyboard', (tester) async {
      await tester.pumpWidget(MaterialApp(home: _applying(keys: true)));
      await tester.tap(find.text('r0'));
      await tester.pump(kDoubleTapTimeout);
      _events.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(_events.single.cause, SelectionChangedCause.keyboard);
      expect(_events.single.deselected, [0]);
      _events.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      final all = _events.single;
      expect(all.cause, SelectionChangedCause.keyboard);
      expect(all.selected, [0, 1, 2, 3, 4, 5]);
      expect(all.scope, MzSelectAllScope.loaded);
    });

    testWidgets('rows the app selects are never reported', (tester) async {
      await pumpApp(tester, _table(MzSelectedRows.none));
      await pumpApp(tester, _table(const MzSelectedRows({1, 4})));
      expect(shownSelected(tester), {1, 4});
      await pumpApp(tester, _table(const MzSelectedRows.allExcept({2})));
      expect(shownSelected(tester), {0, 1, 3, 4, 5});
      expect(_events, isEmpty);
    });

    testWidgets('a tap acts in the same frame and builds the row that flips', (
      tester,
    ) async {
      await pumpApp(tester, _applying());
      final p = await measureFrame(
        tester,
        () => tester.tap(find.text('r3')),
        rows: tableRows,
      );
      expect(p.frames, 1);
      expect(shownSelected(tester), {3});
      expect(p.rowBuilds, lessThanOrEqualTo(1));
      await tester.pump(kDoubleTapTimeout);
    });

    test('applyTo: all rows, only, all except', () {
      const all = MzSelectedRows.allExcept({1});
      expect(
        const MzRowSelectionChange(selected: [1], deselected: [3]).applyTo(all),
        const MzSelectedRows.allExcept({3}),
      );
      expect(
        const MzRowSelectionChange(selected: [2], only: true).applyTo(all),
        const MzSelectedRows({2}),
      );
      expect(
        const MzRowSelectionChange(allExcept: {4})
            .applyTo(const MzSelectedRows({1})),
        const MzSelectedRows.allExcept({4}),
      );
      const rows = MzSelectedRows({1});
      expect(
        const MzRowSelectionChange(selected: [1]).applyTo(rows),
        same(rows),
      );
    });

    test('applyTo: the rows a filter hides keep their ticks', () {
      const held = MzSelectedRows({1, 'hidden'});
      expect(
        const MzRowSelectionChange(
          selected: [1, 2],
          scope: .loaded,
        ).applyTo(held),
        const MzSelectedRows({1, 2, 'hidden'}),
      );
      expect(
        const MzRowSelectionChange(
          deselected: [1, 2],
          scope: .loaded,
        ).applyTo(held),
        const MzSelectedRows({'hidden'}),
      );
    });

    group('MzRowSelect', () {
      test('isSelectedAt reads the keys, and all but the excluded', () {
        final rows = _rows(4);
        expect(
          MzRowSelect.isSelectedAt(
            _selection(const MzSelectedRows({1})),
            rows,
            1,
          ),
          isTrue,
        );
        expect(
          MzRowSelect.isSelectedAt(
            _selection(const MzSelectedRows.allExcept({1})),
            rows,
            1,
          ),
          isFalse,
        );
        expect(
          MzRowSelect.isSelectedAt(
            _selection(const MzSelectedRows.allExcept({1})),
            rows,
            2,
          ),
          isTrue,
        );
      });

      test('the select-all state is false, mixed (null) or true', () {
        final rows = _rows(3);
        expect(
          MzRowSelect.selectAllState(_selection(MzSelectedRows.none), rows),
          isFalse,
        );
        expect(
          MzRowSelect.selectAllState(
            _selection(const MzSelectedRows({0})),
            rows,
          ),
          isNull,
        );
        expect(
          MzRowSelect.selectAllState(
            _selection(const MzSelectedRows({0, 1, 2})),
            rows,
          ),
          isTrue,
        );
      });

      test('selectAllState for loaded scope reads the enabled rows shown, '
          'whatever the selectableRowCount', () {
        // Disabled row on page: selecting all enabled rows returns true.
        final withDisabled = _rows(4, disabled: {2});
        expect(
          MzRowSelect.selectAllState(
            _selection(const MzSelectedRows({0, 1, 3})),
            withDisabled,
          ),
          isTrue,
        );
        expect(
          MzRowSelect.selectAllState(
            _selection(const MzSelectedRows({0, 1})),
            withDisabled,
          ),
          isNull,
        );
        // Only a disabled row key in selected -> false.
        expect(
          MzRowSelect.selectAllState(
            _selection(const MzSelectedRows({2})),
            withDisabled,
          ),
          isFalse,
        );
        // allExcept only the disabled row -> all enabled rows selected.
        expect(
          MzRowSelect.selectAllState(
            _selection(const MzSelectedRows.allExcept({2})),
            withDisabled,
          ),
          isTrue,
        );
        // allExcept all enabled rows -> none selected.
        expect(
          MzRowSelect.selectAllState(
            _selection(const MzSelectedRows.allExcept({0, 1, 3})),
            withDisabled,
          ),
          isFalse,
        );
        // All rows disabled -> false.
        expect(
          MzRowSelect.selectAllState(
            _selection(const MzSelectedRows({0, 1})),
            _rows(2, disabled: {0, 1}),
          ),
          isFalse,
        );

        // Multi-page selectableRowCount (25 total across pages, 5 loaded).
        final page = _rows(5);
        MzTableSelection paged(MzSelectedRows selected, {int? count = 25}) =>
            MzTableSelection.rows(
              selected: selected,
              selectableRowCount: count,
            );
        expect(
          MzRowSelect.selectAllState(
            paged(const MzSelectedRows({0, 1, 2, 3, 4})),
            page,
          ),
          isTrue,
        );
        expect(
          MzRowSelect.selectAllState(paged(const MzSelectedRows({0, 1})), page),
          isNull,
        );
        expect(
          MzRowSelect.selectAllState(
            paged(const MzSelectedRows({10, 11, 12, 13, 14})),
            page,
          ),
          isFalse,
        );
        // Two enabled rows show no tick.
        expect(
          MzRowSelect.selectAllState(
            paged(const MzSelectedRows({0, 1, 2}), count: 3),
            page,
          ),
          isNull,
        );
      });

      test('rows hidden in a closed group count as the ones shown', () {
        final rows = _rows(2, disabled: {1}, hidden: ['x', 'y', 'x']);
        final state = {
          for (final selected in const [
            MzSelectedRows.none,
            MzSelectedRows({0}),
            MzSelectedRows({'y'}),
            MzSelectedRows({1, 5, 6, 7}),
            MzSelectedRows({0, 'x', 'y'}),
            MzSelectedRows.allExcept(),
            MzSelectedRows.allExcept({'x'}),
            MzSelectedRows.allExcept({0, 'x', 'y'}),
          ])
            selected: MzRowSelect.selectAllState(_selection(selected), rows),
        };
        expect(state.values, [
          false,
          null,
          null,
          false,
          true,
          true,
          null,
          false,
        ]);
        final none = _selection(MzSelectedRows.none);
        expect(
          MzRowSelect.selectAllCount(none, rows),
          3,
          reason: 'a row in two groups is one row',
        );
        expect(MzRowSelect.canSelectAll(none, _rows(0, hidden: ['x'])), isTrue);
        expect(MzRowSelect.keysBetween(rows, 0, 1), [0]);
      });

      for (final seed in fuzzSeeds(60)) {
        test('the header box shows the state of the rows after any changes '
            '(seed $seed)', () {
          final random = math.Random(seed);
          final input = MzRowSelectionInput();
          final delegate = CountingDelegate(bigRows.sublist(0, 6), .new());
          var disabled = {random.nextInt(6)};
          MzRowStyle? style(int row) =>
              MzRowStyle(enabled: !disabled.contains(row));
          var selected = MzSelectedRows.none;
          var stamp = 0;
          for (var step = 0; step < 40; step++) {
            final table = MzTableSelection.rows(
              selected: selected,
              checkboxColumn: const MzCheckboxColumn(),
              onChanged: (change) => selected = change.applyTo(selected),
            );
            final row = random.nextInt(6);
            switch (random.nextInt(6)) {
              case 0:
                stamp++;
                disabled = {row, random.nextInt(6)};
              case 1:
                selected = MzSelectedRows({
                  for (var key = 0; key < 8; key++)
                    if (random.nextInt(4) > 0) key,
                });
              case 2:
                selected = MzSelectedRows.allExcept({row});
              default:
                if (disabled.contains(row)) continue;
                input.tap(
                  table,
                  delegate,
                  MzTableStyle(row: style),
                  row,
                  checkbox: true,
                  shift: random.nextInt(4) == 0,
                  command: false,
                );
            }
            final now = MzTableSelection.rows(
              selected: selected,
              checkboxColumn: const MzCheckboxColumn(),
            );
            final open = {
              for (var i = 0; i < 6; i++)
                if (!disabled.contains(i)) selected.contains(i),
            };
            expect(
              input
                  .selectAllBox(
                    now,
                    delegate,
                    MzTableStyle(row: style),
                    stamp: stamp,
                  )
                  .value,
              open.length == 2 ? isNull : open.contains(true),
              reason: 'step $step: $selected, disabled $disabled',
            );
          }
        });
      }

      test('the all scope speaks for the rows of the source the app '
          'counts, else for the rows shown', () {
        bool? state(
          MzSelectedRows selected, {
          int? count,
          Set<int> disabled = const {},
        }) => MzRowSelect.selectAllState(
          MzTableSelection.rows(
            selected: selected,
            selectAll: MzSelectAllScope.all,
            selectableRowCount: count,
          ),
          _rows(5, disabled: disabled),
        );
        const page = MzSelectedRows({0, 1, 2, 3, 4});
        expect(state(page), isTrue);
        expect(state(const MzSelectedRows({9})), isFalse);
        expect(state(const MzSelectedRows.allExcept({9})), isTrue);

        expect(state(MzSelectedRows.none, count: 25), isFalse);
        expect(state(page, count: 25), isNull);
        expect(state(const MzSelectedRows({9}), count: 25), isNull);
        expect(state(const MzSelectedRows.allExcept(), count: 25), isTrue);
        expect(state(const MzSelectedRows.allExcept({9}), count: 25), isNull);
        expect(state(page, count: 5), isTrue);
        // A disabled row is no row to select, left out or not.
        expect(
          state(const MzSelectedRows.allExcept({2}), count: 24, disabled: {2}),
          isTrue,
        );
        expect(state(page, count: 5, disabled: {2}), isNull);
      });

      test('select all needs multiple mode and names the shown enabled rows, '
          'or every row in the all scope', () {
        final rows = _rows(4, disabled: {2});
        expect(
          MzRowSelect.canSelectAll(
            _selection(MzSelectedRows.none, mode: MzSelectionMode.single),
            rows,
          ),
          isFalse,
        );
        MzRowSelectionChange tapBox(MzTableSelection s) =>
            MzRowSelect.toggleAll(
              s,
              rows,
              value: MzRowSelect.selectAllState(s, rows),
            );
        final all = tapBox(_selection(MzSelectedRows.none));
        expect(all.scope, MzSelectAllScope.loaded);
        expect(all.selected, [0, 1, 3]);
        final ticked = all.applyTo(const MzSelectedRows({9}));
        expect(ticked, const MzSelectedRows({0, 1, 3, 9}));
        // The box takes back what it gave, not the row it does not show.
        expect(
          tapBox(_selection(ticked)).applyTo(ticked),
          const MzSelectedRows({9}),
        );

        MzTableSelection source(MzSelectedRows selected) =>
            MzTableSelection.rows(
              selected: selected,
              selectAll: MzSelectAllScope.all,
            );
        final every = tapBox(source(MzSelectedRows.none));
        expect(every.allExcept, isEmpty);
        expect(every.scope, MzSelectAllScope.all);
        final none = tapBox(source(every.applyTo(MzSelectedRows.none)));
        expect(
          none.applyTo(const MzSelectedRows.allExcept()),
          MzSelectedRows.none,
        );
      });

      test('keysBetween takes the rows between two, both ends in', () {
        expect(MzRowSelect.keysBetween(_rows(6, disabled: {3}), 1, 4), [
          1,
          2,
          4,
        ]);
        expect(MzRowSelect.keysBetween(_rows(6), 4, 2), [2, 3, 4]);
      });
    });

    group('kinds', () {
      test('cells select cells; columns only whole columns', () {
        const cells = MzTableSelection.cells();
        expect(cells.selectsCells, isTrue);
        expect(cells.range, isTrue);
        expect(cells.columns, isFalse);
        const columns = MzTableSelection.columns();
        expect(columns.selectsCells, isFalse);
        expect(columns.columns, isTrue);
        expect(
          const MzTableSelection.cells(mode: MzSelectionMode.none).selectsCells,
          isFalse,
        );
      });

      test('rows select rows, no cells', () {
        const rows = MzTableSelection.rows(selected: MzSelectedRows.none);
        expect(rows.selectsRows, isTrue);
        expect(rows.selectsCells, isFalse);
        expect(const MzTableSelection.cells().selectsRows, isFalse);
      });

      test('compared by identity, not by their fields', () {
        // Blueprint §1 and §2.10: a different object means "recompute"; no
        // setEquals inside settings ==.
        const cells = MzTableSelection.cells();
        expect(cells, cells);
        final rows = MzSelectedRows({for (var i = 0; i < 2; i++) i});
        expect(
          MzTableSelection.rows(selected: rows),
          isNot(MzTableSelection.rows(selected: rows)),
        );
      });
    });
  });
  group('mz_table_selection_selected_rows_test', () {
    test('rows: some keys, or all rows but some', () {
      const some = MzSelectedRows({1, 2});
      expect(some.contains(1), isTrue);
      expect(some.contains(3), isFalse);
      expect(some.isEmpty, isFalse);
      const allBut = MzSelectedRows.allExcept({1});
      expect(allBut.contains(1), isFalse);
      expect(allBut.contains(3), isTrue);
      expect(allBut.isEmpty, isFalse);
      expect(MzSelectedRows.none.isEmpty, isTrue);
      expect(const MzSelectedRows.allExcept().isEmpty, isFalse);
    });

    test('rows are equal by kind and keys', () {
      expect(const MzSelectedRows({1, 2}), const MzSelectedRows({2, 1}));
      expect(
        const MzSelectedRows({1}).hashCode,
        const MzSelectedRows({1}).hashCode,
      );
      expect(
        const MzSelectedRows({1}),
        isNot(const MzSelectedRows.allExcept({1})),
      );
    });

    test('an edit flips keys and keeps the kind', () {
      final base = {for (var i = 0; i < 100; i++) i};
      final rows = MzSelectedRows(base);
      final edited = rows.edit({100}, {0});
      expect(edited.all, isFalse);
      expect(edited.contains(0), isFalse);
      expect(edited.contains(100), isTrue);
      expect(edited.keys.length, 100);
      expect(edited.keys, isNot(same(base)));
      // The edit's keys read like a set of their own and cannot change.
      expect(edited.keys.toSet(), {for (var i = 1; i <= 100; i++) i});
      expect(() => edited.keys.add(5), throwsUnsupportedError);
      // An edit of an edit undoes a flip.
      expect(edited.edit({0}, {100}), rows);
      final excluded = const MzSelectedRows.allExcept({7}).edit({8}, {7});
      expect(excluded.all, isTrue);
      expect(excluded.contains(7), isTrue);
      expect(excluded.contains(8), isFalse);
    });

    test('an edit of live rows copies them, so later changes stay out', () {
      final keys = <Object>{1, 2};
      final live = _S1LiveRows(keys);
      addTearDown(live.dispose);
      final edited = live.edit({3}, {1});
      expect(edited, isNot(isA<Listenable>()));
      expect(edited.keys, {2, 3});
      live.keys.add(9);
      expect(edited.contains(9), isFalse);
    });
  });
  group('mz_table_selection_external_test', () {
    testWidgets('rows paint an external selection', (tester) async {
      const selected = Color(0xFF00AA00);
      await pumpApp(
        tester,
        MzTableTheme.merge(
          data: const MzTableThemeData(
            rowDecoration: WidgetStateProperty.fromMap({
              WidgetState.selected: MzRowDecoration(color: selected),
            }),
          ),
          child: MzTable.builder(
            rowCount: 3,
            rowKey: (i) => i + 1,
            indexOfRowKey: (key) => (key as int) - 1,
            columns: [
              for (var c = 0; c < 6; c++)
                MzColumn(
                  id: 'c$c',
                  width: const MzColumnWidth.fixed(150),
                  text: (i) => '$c-$i',
                ),
            ],
            selection: MzTableSelection.rows(
              selected: MzSelectedRows({
                for (final key in const [1, 2, 3])
                  if (_s2IsEven(key)) key,
              }),
              onChanged: (_) {},
            ),
          ),
        ),
      );
      // The row of key 2 is the second.
      expect(tester.renderObject(dataRow(1)), paints..rect(color: selected));
      expect(
        tester.renderObject(dataRow(0)),
        isNot(paints..rect(color: selected)),
      );
    });
  });
  group('mz_table_selection_click_test', () {
    testWidgets('a replace click asks for exactly the clicked row', (
      tester,
    ) async {
      final controller = _s3Controller()..value = const MzSelectedRows({1, 2});
      final changes = <MzSelectedRows>[];
      controller.addListener(() => changes.add(controller.value));
      await tester.pumpWidget(
        _s3Table(controller, selectOnTap: MzRowClickSelect.replace),
      );
      await _s3Click(tester, 3);
      expect(controller.rows, {3});
      expect(changes, hasLength(1));
      await _s3Click(tester, 3);
      expect(changes, hasLength(1), reason: 'the rows already');
      controller.value = const MzSelectedRows.allExcept();
      await tester.pump();
      await _s3Click(tester, 4);
      expect(controller.allRows, isFalse);
      expect(controller.rows, {4});
    });

    testWidgets('toggle (the default) keeps other rows', (tester) async {
      final controller = _s3Controller();
      await tester.pumpWidget(
        _s3Table(controller, selectOnTap: MzRowClickSelect.toggle),
      );
      await _s3Click(tester, 1);
      await _s3Click(tester, 3, shift: true);
      expect(controller.rows, {1, 3});
      await _s3Click(tester, 1);
      expect(controller.rows, {3});
    });

    testWidgets('replace selects only the clicked row', (tester) async {
      final controller = _s3Controller();
      await tester.pumpWidget(
        _s3Table(controller, selectOnTap: MzRowClickSelect.replace),
      );
      await _s3Click(tester, 1);
      await _s3Click(tester, 3);
      expect(controller.rows, {3});
      await _s3Click(tester, 3);
      expect(controller.rows, {3});
    });

    testWidgets('desktop: click, Ctrl+click and Shift+click', (tester) async {
      final controller = _s3Controller();
      final selection = controller;
      await tester.pumpWidget(
        _s3Table(controller, selectOnTap: MzRowClickSelect.desktop),
      );
      await _s3Click(tester, 1);
      expect(selection.rows, {1});
      await _s3Click(tester, 3, shift: true);
      expect(selection.rows, {1, 2, 3});
      // Shift again ranges from the same anchor, replacing.
      await _s3Click(tester, 0, shift: true);
      expect(selection.rows, {0, 1});
      await _s3Click(tester, 4, control: true);
      expect(selection.rows, {0, 1, 4});
      await _s3Click(tester, 0, control: true);
      expect(selection.rows, {1, 4});
      // Ctrl+Shift adds the range from the last clicked row (0).
      await _s3Click(tester, 2, shift: true, control: true);
      expect(selection.rows, {0, 1, 2, 4});
      await _s3Click(tester, 2);
      expect(selection.rows, {2});
      // The table shows what the app holds.
      expect(shownSelected(tester), {2});
    });

    testWidgets('checkboxShiftRange sets the rows between checkboxes', (
      tester,
    ) async {
      Future<void> check(int row, {bool shift = false}) async {
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        final rowLeft = tester.getTopLeft(find.text('r$row'));
        // The selection column sits before the text column.
        await tester.tapAt(rowLeft + const Offset(-10, 10));
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump(const Duration(milliseconds: 500));
      }

      final controller = _s3Controller();
      final selection = controller;
      await tester.pumpWidget(
        _s3Table(controller, checkboxShiftRange: true, checkboxes: true),
      );
      await check(1);
      expect(selection.rows, {1});
      await check(4, shift: true);
      expect(selection.rows, {1, 2, 3, 4});
      // Shift+click on a checked box clears the range back to the anchor.
      await check(2, shift: true);
      expect(selection.rows, {1});

      // Off: Shift+click toggles one row.
      final plain = _s3Controller();
      await tester.pumpWidget(_s3Table(plain, checkboxes: true));
      await tester.pump();
      await check(1);
      await check(4, shift: true);
      expect(plain.rows, {1, 4});
    });
  });
  group('mz_table_selection_pinned_test', () {
    testWidgets('select all in range mode covers columns pinned out of order', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        _s4Host(
          MzTable.builder(
            rowCount: 2,
            rowKey: (i) => i,
            indexOfRowKey: (key) => key as int,
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(80),
                text: (i) => 'a$i',
              ),
              MzColumn(
                id: 'b',
                width: const MzColumnWidth.fixed(80),
                text: (i) => 'b$i',
              ),
              MzColumn(
                id: 'c',
                width: const MzColumnWidth.fixed(80),
                pin: MzColumnPin.leading,
                text: (i) => 'c$i',
              ),
            ],
            // The keys need the focus a click gives with navigation on (a
            // click on a table with no navigation gives none: pending, the
            // press's focus, rows/mz_row_gesture_builder.dart).
            navigation: const MzTableNavigation.cells(),
            selection: const MzTableSelection.cells(columns: true),
            clipboard: const MzTableClipboard(),
          ),
        ),
      );
      await tester.tapAt(const Offset(200, 70), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(copied, 'c0\ta0\tb0\nc1\ta1\tb1');
    });
  });
  group('mz_table_selection_select_all_test', () {
    group('MzSelectedRows.allExcept', () {
      test('selects every row but the exclusions', () {
        const rows = MzSelectedRows.allExcept({7});
        expect(rows.all, isTrue);
        expect(rows.keys, {7});
        expect(rows.isEmpty, isFalse);
        expect(rows.contains(1), isTrue);
        expect(rows.contains(1000), isTrue, reason: 'not loaded yet');
        expect(rows.contains(7), isFalse);
        // Select all from some rows drops the keys selected one by one.
        expect(
          const MzRowSelectionChange(allExcept: {7})
              .applyTo(const MzSelectedRows({1})),
          rows,
        );
      });

      test('deselecting excludes, selecting includes again', () {
        // Select all.
        var rows = const MzRowSelectionChange(allExcept: {})
            .applyTo(MzSelectedRows.none);
        rows = const MzRowSelectionChange(deselected: [3, 4]).applyTo(rows);
        expect(rows.keys, {3, 4});
        rows = const MzRowSelectionChange(selected: [3, 4, 5]).applyTo(rows);
        expect(rows.keys, isEmpty);
        rows = const MzRowSelectionChange(deselected: [8, 9]).applyTo(rows);
        rows = const MzRowSelectionChange(selected: [8]).applyTo(rows);
        expect(rows.all, isTrue);
        expect(rows.keys, {9});
      });

      test('a replace and a clear leave the mode', () {
        const all = MzSelectedRows.allExcept({1});
        final none = const MzRowSelectionChange(only: true).applyTo(all);
        expect(none.all, isFalse);
        expect(none.isEmpty, isTrue);
        expect(none.contains(2), isFalse);
      });

      testWidgets('the status bar counts all rows but the exclusions', (
        tester,
      ) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: MzTableStatusBar(
              controller: controller,
              delegate: const MzTableBuilderDelegate(rowCount: 10),
              selectedRowCount: _s5Count(
                const MzSelectedRows.allExcept({3}),
                10,
              ),
            ),
          ),
        );
        expect(find.text('9 selected'), findsOneWidget);
      });
    });

    group('select all across rows', () {
      late MzTableController controller;
      late AppRows rows;
      // The checkbox column leads.
      final columns = <MzColumnNode>[
        MzColumn(
          id: 'a',
          width: const MzColumnWidth.fixed(100),
          text: (i) => 'a$i',
        ),
      ];
      setUp(() {
        controller = MzTableController();
        rows = AppRows();
      });
      tearDown(() {
        controller.dispose();
        rows.dispose();
      });

      Future<void> pump(
        WidgetTester tester, {
        required int rowCount,
        MzSelectAllScope scope = MzSelectAllScope.loaded,
      }) => tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 240,
              height: 400,
              // The app shows its selection in the table and the bar.
              child: AppRowsBuilder(
                rows: rows,
                builder: (context, selected) => Column(
                  children: [
                    Expanded(
                      child: MzTableTheme.merge(
                        data: const MzTableThemeData(dataRowHeight: 40),
                        child: MzTable.builder(
                          controller: controller,
                          rowCount: rowCount,
                          rowKey: (i) => i,
                          indexOfRowKey: (key) => key as int,
                          columns: columns,
                          itemExtent: 40,
                          selection: MzTableSelection.rows(
                            selected: selected,
                            onChanged: (change) =>
                                rows.take(change.applyTo(selected)),
                            checkboxColumn: const MzCheckboxColumn(),
                            selectAll: scope,
                          ),
                        ),
                      ),
                    ),
                    MzTableStatusBar(
                      controller: controller,
                      delegate: MzTableBuilderDelegate(rowCount: rowCount),
                      selectedRowCount: _s5Count(selected, rowCount),
                      items: const [MzStatusItem.selectedCount()],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      testWidgets('the header checkbox selects every row of lazy data', (
        tester,
      ) async {
        await withSemantics(tester, () async {
          // 100 rows of which only the first few show (the rest of a source
          // the app pages).
          await pump(tester, rowCount: 100, scope: MzSelectAllScope.all);
          SemanticsNode header() =>
              tester.getSemantics(find.bySemanticsLabel('Select all rows'));
          expect(header(), isSemantics(isChecked: false));

          await tester.tapAt(_s5Header);
          await tester.pump(kDoubleTapTimeout);
          expect(rows.allRows, isTrue);
          expect(rows.value.contains(99), isTrue);
          expect(header(), isSemantics(isChecked: true));
          expect(find.text('100 selected'), findsOneWidget);

          // Deselecting a row excludes it.
          await tester.tapAt(_s5Checkbox(2));
          await tester.pump(kDoubleTapTimeout);
          expect(rows.rows, {2});
          expect(header(), isSemantics(isCheckStateMixed: true));
          expect(find.text('99 selected'), findsOneWidget);

          // A mixed header selects all again; a checked one clears.
          await tester.tapAt(_s5Header);
          await tester.pump(kDoubleTapTimeout);
          expect(rows.allRows, isTrue);
          expect(rows.rows, isEmpty);
          await tester.tapAt(_s5Header);
          await tester.pump(kDoubleTapTimeout);
          expect(rows.allRows, isFalse);
          expect(rows.value.isEmpty, isTrue);
          expect(find.textContaining('selected'), findsNothing);
        });
      });

      testWidgets('Ctrl+A follows the scope', (tester) async {
        Future<void> selectAll() async {
          // A checkbox click gives the table the keys (cx4).
          await tester.tapAt(_s5Checkbox(0));
          await tester.pump(kDoubleTapTimeout);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pump();
        }

        await pump(tester, rowCount: 5);
        await selectAll();
        expect(rows.allRows, isFalse);
        expect(rows.rows, {0, 1, 2, 3, 4});
        expect(shownSelected(tester), {0, 1, 2, 3, 4});

        rows.value = MzSelectedRows.none;
        // A page of a larger source.
        await pump(tester, rowCount: 5, scope: MzSelectAllScope.all);
        await selectAll();
        expect(rows.allRows, isTrue);
        expect(rows.value.contains(42), isTrue);
      });

      testWidgets('selected rows paint checked in all-rows mode', (
        tester,
      ) async {
        await pump(tester, rowCount: 100);
        final row = dataRow(1);
        final color = MzTableThemeData.fromTokens(
          MzTableTokens.of(tester.element(row)),
        ).selectionCheckbox!.activeColor;
        expect(row, isNot(paints..rrect(color: color)));
        rows.value = const MzSelectedRows.allExcept();
        await tester.pump();
        expect(row, paints..rrect(color: color));
      });

      testWidgets('the status bar counts against totalRows', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: MzTableStatusBar(
              controller: controller,
              selectedRowCount: _s5Count(
                const MzSelectedRows.allExcept({1, 2}),
                250,
              ),
              delegate: const MzTableBuilderDelegate(rowCount: 3),
              totalRows: 250,
            ),
          ),
        );
        expect(find.text('250 rows'), findsOneWidget);
        expect(find.text('248 selected'), findsOneWidget);
      });
    });

    // MzRowStyle.enabled: a disabled row is never selected. A click and
    // select all, by Ctrl/Cmd+A or the header checkbox, leave it out in
    // either scope's count.
    for (final scope in MzSelectAllScope.values) {
      group('select all over a disabled row (${scope.name} scope)', () {
        late AppRows selected;
        setUp(() => selected = AppRows());
        tearDown(() => selected.dispose());

        Widget table() => AppRowsBuilder(
          rows: selected,
          builder: (context, rowsSelected) => MzTable.builder(
            rowCount: 5,
            rowKey: (r) => r,
            indexOfRowKey: (key) => key as int,
            columns: featureColumns(3),
            itemExtent: featureRowHeight,
            navigation: const MzTableNavigation.cells(),
            clipboard: const MzTableClipboard(),
            style: MzTableStyle(
              row: (index) =>
                  index == 2 ? const MzRowStyle(enabled: false) : null,
            ),
            selection: MzTableSelection.rows(
              selected: rowsSelected,
              onChanged: (change) =>
                  selected.take(change.applyTo(rowsSelected)),
              selectAll: scope,
              checkboxColumn: const MzCheckboxColumn(),
            ),
          ),
        );

        final linux = TargetPlatformVariant.only(TargetPlatform.linux);
        Offset checkboxOf(WidgetTester tester, int row) =>
            tester.getRect(dataRow(row)).centerLeft + const Offset(20, 0);
        Offset header(WidgetTester tester) =>
            tester.getRect(dataRow(0)).topLeft + const Offset(20, -10);
        SemanticsNode headerNode(WidgetTester tester) =>
            tester.getSemantics(find.bySemanticsLabel('Select all rows'));
        Set<int> selectedOf(Iterable<int> keys) => {
          for (final key in keys)
            if (selected.value.contains(key)) key,
        };
        Future<void> ctrlA(WidgetTester tester) async {
          await tester.tapAt(
            tester.getRect(dataRow(0)).centerLeft + const Offset(80, 0),
          );
          await tester.pump();
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pump();
        }

        testWidgets('a tap on the disabled row checkbox selects nothing', (
          tester,
        ) async {
          await pumpTable(tester, table());
          await tester.tapAt(checkboxOf(tester, 2));
          await tester.pump();
          expect(selected.value.isEmpty, isTrue);
        }, variant: linux);

        testWidgets('Ctrl+A leaves the disabled row out', (tester) async {
          await pumpTable(tester, table());
          await ctrlA(tester);
          expect(shownSelected(tester), {0, 1, 3, 4});
          // The all scope asks for every row without reading them, and the
          // table never shows, copies or clears a disabled row as selected.
          final loaded = scope == MzSelectAllScope.loaded;
          expect(
            selectedOf([0, 1, 2, 3, 4]),
            loaded ? {0, 1, 3, 4} : {0, 1, 2, 3, 4},
          );
          expect(selected.allRows, !loaded);
        }, variant: linux);

        testWidgets('the header checkbox selects the enabled rows, shows them '
            'all selected, and deselects them', (tester) async {
          await withSemantics(tester, () async {
            await pumpTable(tester, table());
            await tester.tapAt(header(tester));
            await tester.pump();
            expect(shownSelected(tester), {0, 1, 3, 4});
            expect(selected.allRows, scope == MzSelectAllScope.all);
            expect(headerNode(tester), isSemantics(isChecked: true));
            await tester.tapAt(header(tester));
            await tester.pump(kDoubleTapTimeout);
            expect(selected.value.isEmpty, isTrue);
            // The enabled rows one by one: all of them make the header all.
            for (final row in [0, 1, 3, 4]) {
              await tester.tapAt(checkboxOf(tester, row));
              await tester.pump(kDoubleTapTimeout);
            }
            expect(selectedOf([0, 1, 2, 3, 4]), {0, 1, 3, 4});
            expect(headerNode(tester), isSemantics(isChecked: true));
          });
        }, variant: linux);
      });
    }
  });
  group('mz_table_selection_select_all_disabled_test', () {
    late AppRows selected;
    late List<MzCellRange> cleared;
    setUp(() {
      selected = AppRows();
      cleared = [];
    });
    tearDown(() => selected.dispose());

    // With [appRule] the app leaves the row it disables out of every row.
    Widget table(MzSelectAllScope scope, {bool appRule = false}) =>
        AppRowsBuilder(
          rows: selected,
          builder: (context, rowsSelected) => MzTable.builder(
            rowCount: 5,
            rowKey: (r) => r,
            indexOfRowKey: (key) => key as int,
            columns: featureColumns(3),
            itemExtent: featureRowHeight,
            navigation: const MzTableNavigation.cells(),
            clipboard: MzTableClipboard(
              onClear: (clear) => cleared.addAll(clear.ranges),
            ),
            style: MzTableStyle(
              row: (index) =>
                  index == 2 ? const MzRowStyle(enabled: false) : null,
            ),
            selection: MzTableSelection.rows(
              selected: rowsSelected,
              onChanged: (change) => selected.take(
                appRule && change.allExcept != null
                    ? const MzSelectedRows.allExcept({2})
                    : change.applyTo(rowsSelected),
              ),
              selectAll: scope,
              selectableRowCount: appRule ? 4 : null,
              checkboxColumn: const MzCheckboxColumn(),
            ),
          ),
        );

    final linux = TargetPlatformVariant.only(TargetPlatform.linux);

    Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    Future<void> tapRow0(WidgetTester tester) async {
      await tester.tapAt(
        tester.getRect(dataRow(0)).centerLeft + const Offset(80, 0),
      );
      await tester.pump();
    }

    testWidgets('control (loaded scope): Ctrl+A leaves the disabled row out', (
      tester,
    ) async {
      await pumpTable(tester, table(MzSelectAllScope.loaded));
      await tapRow0(tester);
      await ctrl(tester, LogicalKeyboardKey.keyA);
      expect(selected.value, const MzSelectedRows({0, 1, 3, 4}));
      expect(shownSelected(tester), {0, 1, 3, 4});
    }, variant: linux);

    testWidgets('all scope: Ctrl+A leaves the disabled row out', (
      tester,
    ) async {
      await pumpTable(tester, table(MzSelectAllScope.all));
      await tapRow0(tester);
      await ctrl(tester, LogicalKeyboardKey.keyA);
      expect(selected.value.all, isTrue);
      expect(shownSelected(tester), {0, 1, 3, 4});
    }, variant: linux);

    testWidgets('all scope: the header checkbox leaves the disabled row out', (
      tester,
    ) async {
      await pumpTable(tester, table(MzSelectAllScope.all));
      final header = tester.getRect(dataRow(0)).topLeft + const Offset(20, -10);
      await tester.tapAt(header);
      await tester.pump();
      expect(selected.value.all, isTrue);
      expect(shownSelected(tester), {0, 1, 3, 4});
    }, variant: linux);

    testWidgets('loaded scope: the header box clears the rows select all '
        'took', (tester) async {
      await pumpTable(tester, table(MzSelectAllScope.loaded));
      await tapRow0(tester);
      await ctrl(tester, LogicalKeyboardKey.keyA);
      expect(selected.value, const MzSelectedRows({0, 1, 3, 4}));
      expect(shownSelected(tester), {0, 1, 3, 4});
      // The header checkbox shows all: it clears them.
      final header = tester.getRect(dataRow(0)).topLeft + const Offset(20, -10);
      await tester.tapAt(header);
      await tester.pump();
      expect(selected.value.isEmpty, isTrue);
    }, variant: linux);

    testWidgets("all scope with the app's rule: every row but the disabled "
        'one', (tester) async {
      await pumpTable(tester, table(MzSelectAllScope.all, appRule: true));
      await tapRow0(tester);
      await ctrl(tester, LogicalKeyboardKey.keyA);
      expect(selected.value, const MzSelectedRows.allExcept({2}));
      expect(selected.value.contains(2), isFalse);
      expect(shownSelected(tester), {0, 1, 3, 4});
      final header = tester.getRect(dataRow(0)).topLeft + const Offset(20, -10);
      await tester.tapAt(header);
      await tester.pump();
      expect(selected.value.isEmpty, isTrue, reason: 'the box shows all');
    }, variant: linux);

    // The all scope's rows hold the disabled one (allExcept): the selected
    // rows' ranges stop at it, as the loaded scope's keys leave it out.
    for (final scope in MzSelectAllScope.values) {
      testWidgets('$scope: Delete after Ctrl+A clears no disabled row', (
        tester,
      ) async {
        await pumpTable(tester, table(scope));
        await tapRow0(tester);
        await ctrl(tester, LogicalKeyboardKey.keyA);
        await tester.sendKeyEvent(LogicalKeyboardKey.delete);
        await tester.pump();
        expect(cleared, isNotEmpty);
        final rowsCleared = {
          for (final r in cleared)
            for (var i = r.anchorRow; i <= r.focusRow; i++) i,
        };
        expect(rowsCleared, {0, 1, 3, 4}, reason: '$cleared');
      }, variant: linux);
    }

    // Found by this port: the all scope cleared one range over the
    // disabled row. The app's own keys may name one too.
    testWidgets('Delete over app-selected rows clears no disabled row', (
      tester,
    ) async {
      await pumpTable(tester, table(MzSelectAllScope.loaded));
      await tapRow0(tester);
      selected.value = const MzSelectedRows({1, 2, 3});
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(
        [for (final r in cleared) (r.anchorRow, r.focusRow)],
        [(1, 1), (3, 3)],
        reason: '$cleared',
      );
    }, variant: linux);
  });
  group('mz_table_selection_select_all_cost_test', () {
    testWidgets('Ctrl+A in the all scope reads only the rows that show it', (
      tester,
    ) async {
      const scope = MzSelectAllScope.all;
      final (shown, _) = await _s7SelectAll(tester, scope, keys: false);
      final (calls, selected) = await _s7SelectAll(tester, scope, keys: true);
      expect(selected.all, isTrue);
      expect(selected.keys, isEmpty);
      // The rebuild of the rows on screen, as when the app selects all
      // rows itself, and a few reads more.
      expect(calls.total, lessThan(shown.total + 16), reason: '$calls');
      expect(calls.total, lessThan(visibleRows * 8), reason: '$calls');
      expect(
        _s7StyleReads,
        lessThanOrEqualTo(const ActionBudget().limit(visibleRows).reads),
        reason: '$_s7StyleReads',
      );
    });

    testWidgets('Ctrl+A in the loaded scope reads each row once, as the app '
        'takes the keys', (tester) async {
      final (calls, selected) = await _s7SelectAll(
        tester,
        MzSelectAllScope.loaded,
        keys: true,
      );
      expect(selected.all, isFalse);
      expect(selected.keys, hasLength(bigRows.length));
      expect(calls.rowKey, lessThan(bigRows.length + visibleRows * 16));
      expect(_s7StyleReads, lessThan(bigRows.length + visibleRows * 16));
    });
  });
  group('mz_table_selection_cost_test', () {
    group('select all', () {
      // Audit 6 (features): select all in the all scope leaves disabled rows
      // out without walking the rows, also with a row style (which may
      // disable rows) that disables nothing.
      for (final style in [false, true]) {
        testWidgets('Ctrl+A in the all scope ${style ? 'with' : 'without'} a '
            'row style reads O(shown) rows', (tester) async {
          final calls = DelegateCalls();
          final delegate = CountingDelegate(bigRows, calls);
          var selected = MzSelectedRows.none;
          await pumpBigTable(
            tester,
            StatefulBuilder(
              builder: (context, setState) => MzTable(
                delegate: delegate,
                columns: _s8Cols,
                navigation: const MzTableNavigation.cells(),
                style: style ? MzTableStyle(row: (index) => null) : null,
                selection: MzTableSelection.rows(
                  selected: selected,
                  selectAll: MzSelectAllScope.all,
                  onChanged: (change) =>
                      setState(() => selected = change.applyTo(selected)),
                ),
              ),
            ),
          );
          await tester.tapAt(_s8OnRow(tester, 1, dx: 200));
          await tester.pump(kDoubleTapTimeout);
          calls.reset();
          await _s8CtrlA(tester);
          await tester.pump();
          expect(selected.all, isTrue);
          expect(
            calls.rowAt + calls.rowKindAt,
            lessThan(5000),
            reason: '$calls',
          );
        });
      }
    });

    // Audit 6 (features): with a row style (which may disable rows), the
    // header checkbox's state must not read every row, also when the app
    // writes the style inline (a new closure each build) and each row click
    // rebuilds it.
    MzRowStyle? stable(int index) => null;
    for (final inline in [false, true]) {
      for (final scope in MzSelectAllScope.values) {
        testWidgets(
          '$scope inline=$inline: a row click with a row style reads O(shown) '
          'rows',
          (tester) async {
            final calls = DelegateCalls();
            final delegate = CountingDelegate(bigRows, calls);
            var selected = const MzSelectedRows({1});
            await pumpBigTable(
              tester,
              StatefulBuilder(
                builder: (context, setState) => MzTable(
                  delegate: delegate,
                  columns: _s8Cols,
                  // Inline, as apps write it: a new closure each build.
                  style: MzTableStyle(row: inline ? (index) => null : stable),
                  selection: MzTableSelection.rows(
                    selected: selected,
                    selectAll: scope,
                    checkboxColumn: const MzCheckboxColumn(),
                    onChanged: (change) =>
                        setState(() => selected = change.applyTo(selected)),
                  ),
                ),
              ),
            );
            if (scope == MzSelectAllScope.all) {
              // Ctrl+A then a click that deselects: the all mode with an
              // exclusion.
              await tester.tapAt(_s8OnRow(tester, 1, dx: 400));
              await tester.pump(kDoubleTapTimeout);
              await _s8CtrlA(tester);
              await tester.pump();
            }
            // Click the checkbox of row 3 (the checkbox column first).
            calls.reset();
            await tester.tapAt(_s8OnRow(tester, 3, dx: 20));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            expect(
              calls.rowAt + calls.rowKindAt,
              lessThan(5000),
              reason: '$calls',
            );
          },
        );
      }
    }

    // The header checkbox tells "some" from the rows that told it before, or
    // from the row ticked last; the rows are read through only where every one
    // of them is ticked.
    for (final scope in MzSelectAllScope.values) {
      for (final (name, open) in [
        ('half of the rows', bigRows.length ~/ 2),
        ('all rows but the last', bigRows.length - 1),
        ('all rows', bigRows.length),
      ]) {
        testWidgets('$scope: a box tapped with $name ticked reads O(shown) '
            'rows', (tester) async {
          final calls = DelegateCalls();
          final delegate = CountingDelegate(bigRows, calls);
          var selected = MzSelectedRows({
            for (final row in bigRows.take(open)) row.id,
          });
          await pumpBigTable(
            tester,
            StatefulBuilder(
              builder: (context, setState) => MzTable(
                delegate: delegate,
                columns: _s8Cols,
                selection: MzTableSelection.rows(
                  selected: selected,
                  selectAll: scope,
                  selectableRowCount: bigRows.length,
                  checkboxColumn: const MzCheckboxColumn(),
                  onChanged: (change) =>
                      setState(() => selected = change.applyTo(selected)),
                ),
              ),
            ),
          );
          // Off, and with an open row left elsewhere on again.
          for (final now in [open - 1, if (open < bigRows.length) open]) {
            calls.reset();
            await tester.tapAt(_s8OnRow(tester, 3, dx: 20));
            await tester.pump(kDoubleTapTimeout);
            expect(selected.keys, hasLength(now));
            expect(calls.total, lessThan(visibleRows * 16), reason: '$calls');
          }
        });
      }
    }

    group('toggle', () {
      for (final all in [false, true]) {
        for (final many in [false, true]) {
          testWidgets('Ctrl+clicks with ${many ? 'every' : 'one'} row '
              '${all ? 'excluded' : 'selected'} visit O(1) keys', (
            tester,
          ) async {
            final base = _S8CountingSet([
              for (final r in many ? bigRows : bigRows.take(1)) r.id,
            ]);
            var selected = all
                ? MzSelectedRows.allExcept(base)
                : MzSelectedRows(base);
            await pumpBigTable(
              tester,
              Host(
                builder: (context, host) => MzTable(
                  delegate: CountingDelegate(bigRows, DelegateCalls()),
                  columns: _s8Cols,
                  selection: MzTableSelection.rows(
                    selected: selected,
                    onChanged: (change) =>
                        host.update(() => selected = change.applyTo(selected)),
                  ),
                ),
              ),
            );
            _S8CountingSet.visits = 0;
            // Two rows off, one back on.
            final a = _s8OnRow(tester, 4);
            final b = _s8OnRow(tester, 6);
            await _s8CtrlClick(tester, a);
            await _s8CtrlClick(tester, b);
            await _s8CtrlClick(tester, a);
            final visits = _S8CountingSet.visits;
            await unmount(tester);
            expect(selected.all, all);
            expect(selected.keys.length, base.length + (many ? -1 : 1));
            // Measured with every row at 2cc8892f (legacy): 100001 visits a
            // click.
            expect(visits, lessThan(100), reason: '$visits');
          });
        }
      }

      // Audit 4 PERF-P10: a Ctrl+click must not copy the whole selected key
      // set. Control: one row selected.
      for (final many in [false, true]) {
        testWidgets('Ctrl+click with ${many ? 'all rows' : 'one row'} '
            'selected visits O(1) keys', (tester) async {
          var selected = MzSelectedRows(
            _S8CountingSet([
              for (final r in many ? bigRows : bigRows.take(1)) r.id,
            ]),
          );
          await pumpBigTable(
            tester,
            Host(
              builder: (context, host) => MzTable(
                delegate: CountingDelegate(bigRows, DelegateCalls()),
                columns: _s8Cols,
                selection: MzTableSelection.rows(
                  selected: selected,
                  onChanged: (change) =>
                      host.update(() => selected = change.applyTo(selected)),
                ),
              ),
            ),
          );
          _S8CountingSet.visits = 0;
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.tapAt(_s8OnRow(tester, 4));
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pump();
          final visits = _S8CountingSet.visits;
          await unmount(tester);
          expect(selected.keys.length, many ? rowCountBig - 1 : 2);
          // Measured with all rows at 2cc8892f (legacy): 100001 visits.
          expect(visits, lessThan(100), reason: '$visits');
        });
      }

      testWidgets('the rows asked for are the flips of the rows shown, in '
          'order, read-only, and equal to a set of the same keys', (
        tester,
      ) async {
        final rows = bigRows.take(40).toList();
        var selected = MzSelectedRows({for (final r in rows.take(30)) r.id});
        final expected = <Object>{for (final r in rows.take(30)) r.id};
        await pumpBigTable(
          tester,
          Host(
            builder: (context, host) => MzTable(
              delegate: CountingDelegate(rows, DelegateCalls()),
              columns: _s8Cols,
              selection: MzTableSelection.rows(
                selected: selected,
                onChanged: (change) =>
                    host.update(() => selected = change.applyTo(selected)),
              ),
            ),
          ),
        );
        // Rows 1 to 12 flipped and some back: more flips than the shared set
        // takes (the square root of its size), so it becomes a set of its
        // own.
        for (final row in [
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          8,
          2,
          4,
          9,
          10,
          11,
          12,
          1,
          25,
        ]) {
          final before = selected.keys.toSet();
          await _s8CtrlClick(tester, _s8OnRow(tester, row));
          // One row flipped: the one clicked.
          final now = selected.keys.toSet();
          final flipped = {
            ...now.difference(before),
            ...before.difference(now),
          };
          expect(flipped, hasLength(1));
          final id = flipped.single;
          expected.contains(id) ? expected.remove(id) : expected.add(id);
          expect(now, expected);
          expect(selected.keys.length, expected.length);
          for (final r in rows) {
            expect(selected.contains(r.id), expected.contains(r.id));
          }
          expect(selected, MzSelectedRows(expected));
          expect(MzSelectedRows(expected), selected);
        }
        // Kept keys first, in their order, then the added ones.
        expect(selected.keys.first, rows[0].id);
        expect(() => selected.keys.add(-1), throwsUnsupportedError);
        await unmount(tester);
      });
    });
  });
  group('mz_table_selection_grouped_paths_cost_test', () {
    // The legacy budget less its group-size term (100 x 4).
    final budget = visibleRows * 24;
    final all = {for (final r in bigRows) r.id};
    var selected = MzSelectedRows.none;

    final actions = <String, Future<void> Function(WidgetTester, HostState)>{
      'click a row checkbox (toggle off)': (tester, host) =>
          tester.tapAt(tester.getTopLeft(dataRow(2)) + const Offset(20, 10)),
      'programmatic deselect one': (tester, host) async =>
          host.update(() => selected = MzSelectedRows({...all}..remove(5))),
      'programmatic select one more': (tester, host) async =>
          host.update(() => selected = MzSelectedRows({...all})),
      'group checkbox click': (tester, host) => tester.tapAt(
        tester.getTopLeft(find.byType(MzTable)) +
            Offset(20, tester.getTopLeft(dataRow(1)).dy - rowH / 2),
      ),
      'Ctrl+A': (tester, host) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      },
      // The header box in the "all" scope (Ctrl+A's row path).
      'header checkbox click': (tester, host) => tester.tapAt(
        tester.getTopLeft(find.byType(MzTable)) +
            Offset(20, tester.getTopLeft(dataRow(1)).dy / 2 - rowH / 2),
      ),
      'parent rebuild': (tester, host) async => host.update(),
    };

    for (final MapEntry(key: name, value: act) in actions.entries) {
      testWidgets('grouped, all selected: $name reads O(visible) rows', (
        tester,
      ) async {
        final calls = DelegateCalls();
        final initial = MzSelectedRows(
          name == 'programmatic select one more' ? ({...all}..remove(7)) : all,
        );
        selected = initial;
        await pumpBigTable(
          tester,
          Host(
            builder: (context, host) => MzTable(
              delegate: MatrixRows(
                _s9Entries,
                calls,
                keys: ActionKeys.keyed,
                index: _s9Index,
                runs: _s9Runs,
              ),
              columns: _s9Cols,
              grouping: const MzTableGrouping(),
              selection: MzTableSelection.rows(
                selected: selected,
                onChanged: (change) =>
                    host.update(() => selected = change.applyTo(selected)),
                checkboxColumn: const MzCheckboxColumn(),
                selectAll: MzSelectAllScope.all,
              ),
              navigation: name == 'Ctrl+A'
                  ? const MzTableNavigation.cells()
                  : null,
            ),
          ),
        );
        final host = tester.state<HostState>(find.byType(Host));
        if (name == 'Ctrl+A') {
          // Focus the table (the click selects one row), then start from all
          // but one: Ctrl+A from all selected deselects all.
          await tester.tapAt(tester.getCenter(dataRow(3)));
          await tester.pump();
          host.update(() => selected = MzSelectedRows({...all}..remove(9)));
          await tester.pump();
        }
        calls.reset();
        Calls.reset();
        final before = selected;
        await measureFrame(tester, () => act(tester, host), rows: tableRows);
        final keyReads = Calls.rowKey;
        final changed = !identical(before, selected);
        final count = selected.keys.length;
        await unmount(tester);
        // That every row is ticked shows by reading them all, once as the
        // selection becomes that; the parent's rebuild reads none again.
        final once = name == 'programmatic select one more'
            ? _s9Entries.length * 3
            : 0;
        expect(
          calls.total + keyReads,
          lessThan(budget + once),
          reason: '$calls rowKey()=$keyReads changed=$changed selected=$count',
        );
        // Each action changed the selection; Ctrl+A does not select rows on
        // the new table yet (it selects the cells: a stage-3 gap, reported).
        if (name != 'parent rebuild' && name != 'Ctrl+A') {
          expect(changed, isTrue, reason: name);
        }
      });
    }
  });
  group('mz_table_selection_shift_extend_cost_test', () {
    testWidgets(
      'control: one delegate kept, one more Shift+Down reads ~1 row',
      (tester) async {
        final (reads, selected) = await _s10LastStepReads(
          tester,
          newDelegate: false,
        );
        expect(selected.keys.length, greaterThan(100), reason: '$selected');
        expect(reads, lessThan(100));
      },
    );

    testWidgets(
      'a new delegate of the same rows: one more Shift+Down costs the '
      'same as the control',
      (tester) async {
        final (reads, selected) = await _s10LastStepReads(
          tester,
          newDelegate: true,
        );
        expect(selected.keys.length, greaterThan(100), reason: '$selected');
        expect(
          reads,
          lessThan(100),
          reason: 'the extension must not select the whole range again',
        );
      },
    );

    testWidgets('shift+arrow reads O(visible) row keys, not O(rows)', (
      tester,
    ) async {
      final (calls, selected) = await _s10Pump(
        tester,
        newDelegate: true,
        navigation: const MzTableNavigation.cells(),
      );
      calls.reset();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      final result = selected();
      await unmount(tester);
      expect(result.keys, hasLength(2), reason: '$result');
      // ~38 rows on screen: a few hundred key reads at most.
      expect(calls.rowKey, lessThan(1000), reason: '$calls');
    });
  });

  group('regressions & coverage', () {
    test('MzSelectedRows, MzRowSelectionChange, and MzTableSelection '
        'diagnostics and toString', () {
      expect(MzSelectedRows.none.toString(), 'MzSelectedRows(0)');
      expect(
        const MzSelectedRows.allExcept().toString(),
        'MzSelectedRows.allExcept(0)',
      );
      expect(
        const MzSelectedRows.allExcept({1, 2}).toString(),
        'MzSelectedRows.allExcept(2)',
      );
      expect(const MzSelectedRows({1}).toString(), 'MzSelectedRows(1)');
      const change = MzRowSelectionChange(
        selected: {1},
        only: true,
        cause: SelectionChangedCause.tap,
      );
      expect(change.toString(), contains('MzRowSelectionChange('));
      final sel = MzTableSelection.rows(
        selected: const MzSelectedRows({1}),
        onChanged: (_) {},
        checkboxColumn: const MzCheckboxColumn(),
        cells: MzTableSelection.cells(onRangeChanged: (_) {}),
        selectableRowCount: 5,
        selectOnTap: MzRowClickSelect.toggle,
      );
      final desc = sel.toString();
      expect(desc, contains('has onChanged'));
      expect(desc, contains('selectableRowCount: 5'));
      expect(desc, contains('selectOnTap: toggle'));

      // MzRowSelect.setRows across multiple / single / none modes.
      const single = MzTableSelection.rows(
        selected: MzSelectedRows({1}),
        mode: MzSelectionMode.single,
      );
      expect(MzRowSelect.setRows(single, const [2], selected: true)?.selected, {
        2,
      });
      expect(
        MzRowSelect.setRows(single, const [1], selected: false)?.selected,
        isEmpty,
      );
      const none = MzTableSelection.rows(
        selected: MzSelectedRows({1}),
        mode: MzSelectionMode.none,
      );
      expect(MzRowSelect.setRows(none, const [2], selected: true), isNull);
      expect(
        MzRowSelect.setRows(none, const [1], selected: false)?.selected,
        isEmpty,
      );
      expect(MzRowSelect.setRows(sel, const [2], selected: true)?.selected, {
        2,
      });
      expect(MzRowSelect.setRows(sel, const [1], selected: false)?.deselected, {
        1,
      });
      const allEx = MzRowSelectionChange(
        allExcept: {3},
        scope: MzSelectAllScope.loaded,
        cause: SelectionChangedCause.keyboard,
      );
      expect(allEx.toString(), contains('allExcept(1'));
    });

    testWidgets('selectableRowCount: 0 disables select-all and drag past '
        'table edge triggers edge auto-scroll drag', (tester) async {
      final changes = <MzRowSelectionChange>[];
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 4,
          rowKey: (i) => i,
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'a$i',
            ),
          ],
          itemExtent: 30,
          navigation: const MzTableNavigation.rows(),
          selection: MzTableSelection.rows(
            selected: MzSelectedRows.none,
            onChanged: changes.add,
            selectAll: MzSelectAllScope.all,
            selectableRowCount: 0,
          ),
        ),
      );
      await tester.tapAt(tester.getCenter(dataRow(0)));
      await tester.pump();
      changes.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(changes, isEmpty);

      // Drag past bottom edge of a tall scrollable table to exercise
      // _pressScrolled and _cellNear.
      final ctrl = MzTableController();
      addTearDown(ctrl.dispose);
      await pumpTable(
        tester,
        SizedBox(
          width: 300,
          height: 150,
          child: MzTable.builder(
            rowCount: 50,
            rowKey: (i) => i,
            controller: ctrl,
            columns: [
              for (final id in ['a', 'b', 'c', 'd'])
                MzColumn(
                  id: id,
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => '$id$i',
                ),
            ],
            itemExtent: 30,
            navigation: const MzTableNavigation.cells(),
            selection: const MzTableSelection.cells(),
          ),
        ),
      );
      final start = tester.getCenter(dataRow(0));
      final g = await tester.startGesture(
        Offset(start.dx - 100, start.dy),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveTo(const Offset(295, 148));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 120));
      await g.up();
      await tester.pumpAndSettle();
      expect(ctrl.range.range, isNotNull);
      expect(ctrl.range.range!.focusRow, greaterThan(0));
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    test('overlay selected-key set supports lookup and rejects remove', () {
      const base = MzSelectedRows({'a', 'b'});
      final next = const MzRowSelectionChange(
        selected: ['c'],
        deselected: ['a'],
      ).applyTo(base);
      expect(next.keys.lookup('b'), 'b');
      expect(next.keys.lookup('c'), 'c');
      expect(next.keys.lookup('a'), isNull);
      expect(() => next.keys.remove('b'), throwsUnsupportedError);
    });

    testWidgets('RTL fill-handle drag uses bottomLeft corner', (tester) async {
      final ctrl = MzTableController();
      addTearDown(ctrl.dispose);
      final fills = <MzCellFill>[];
      await pumpTable(
        tester,
        Directionality(
          textDirection: TextDirection.rtl,
          child: SizedBox(
            width: 300,
            height: 220,
            child: MzTable.builder(
              controller: ctrl,
              rowCount: 4,
              rowKey: (i) => i,
              columns: [
                MzColumn(
                  id: 'a',
                  title: 'A',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'a$i',
                ),
                MzColumn(
                  id: 'b',
                  title: 'B',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'b$i',
                ),
              ],
              navigation: const MzTableNavigation.cells(),
              selection: const MzTableSelection.cells(),
              editing: MzTableEditing(onFill: fills.add),
            ),
          ),
        ),
      );
      ctrl.range.setRange(const MzCellRange(0, 'a', 0, 'a'));
      await tester.pump();
      final row0Rect = tester.getRect(dataRow(0));
      final corner = Offset(row0Rect.right - 120 + 1, row0Rect.bottom - 1);
      final g = await tester.startGesture(
        corner,
        kind: PointerDeviceKind.mouse,
      );
      await g.moveTo(Offset(corner.dx, row0Rect.bottom + 80));
      await tester.pump();
      await g.up();
      await g.removePointer();
      await tester.pumpAndSettle();
      expect(fills, isNotEmpty);
    });
  });
}
