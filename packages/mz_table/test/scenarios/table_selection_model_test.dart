// ignore_for_file: implementation_imports, invalid_use_of_internal_member

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart';

import '../support/fuzz_seeds.dart';
import '../support/selection_bench.dart';

// The selection against a plain set of cells: random presses, keys, ticks,
// sorts, moves, rows that arrive, go and come back, columns that are hidden or
// taken away, and disabled rows. After each step the cells that show selected
// are those of the set, and every command takes them.

typedef _Cell = (String column, Object row);

const _columns = ['a', 'b', 'c', 'd', 'e'];

class _Run {
  _Run(this.tester, int seed)
    : random = Random(seed),
      bench = SelectionBench(
        tester,
        rows: [for (var i = 0; i < 7; i++) i],
        columns: _columns,
      );

  final WidgetTester tester;
  final Random random;
  final SelectionBench bench;
  var _next = 100;

  /// The rows a filter keeps from the table.
  final List<Object> _filtered = [];

  /// The cells the user selected and did not take out again, those of hidden
  /// columns and disabled rows too.
  Set<_Cell> cells = {};

  /// The columns the user selected whole, with the rows still to come.
  Set<String> columns = {};

  /// The cells that were selected as their row or column went: the active
  /// range waits for the row of its anchor, any range for its last column.
  Set<_Cell> away = {};

  /// Where Shift starts and what lies beside its block; null where the last
  /// step left that to the table.
  (_Cell, Set<_Cell>)? open;

  void _select({Set<_Cell>? only, Set<String> whole = const {}}) {
    cells = {...?only};
    columns = {...whole};
    away = {};
    open = null;
  }

  List<String> get _shownIds => [
    for (final id in bench.ids)
      if (!bench.hidden.contains(id)) id,
  ];

  Set<Object> get _enabled => {
    for (final key in bench.rows)
      if (!bench.disabled.contains(key)) key,
  };

  /// The selected cells there are to show.
  Set<String> get _expected => {
    for (final key in _enabled)
      for (final id in _shownIds)
        if (columns.contains(id) || cells.contains((id, key))) '$id$key',
  };

  Set<String> get _ticked => {
    for (final key in _enabled)
      if (bench.ticked.contains(key))
        for (final id in _shownIds) '$id$key',
  };

  /// The cells of the ranges, without those of whole columns.
  Set<_Cell> get _held => {
    for (final range in bench.range.ranges)
      if (!range.isColumn && range.anchorRow >= 0)
        if ((
              bench.ids.indexOf('${range.anchorColumn}'),
              bench.ids.indexOf('${range.focusColumn}'),
            )
            case (final a && >= 0, final b && >= 0))
          for (final id in bench.ids.sublist(min(a, b), max(a, b) + 1))
            for (var row = range.rows.$1; row <= range.rows.$2; row++)
              (id, bench.rows[row]),
  };

  T _any<T>(List<T> of) => of[random.nextInt(of.length)];

  Set<_Cell> _block(_Cell from, _Cell to) {
    List<T> between<T>(List<T> all, T a, T b) {
      final (i, j) = (all.indexOf(a), all.indexOf(b));
      return all.sublist(min(i, j), max(i, j) + 1);
    }

    return {
      for (final id in between(bench.ids, from.$1, to.$1))
        for (final key in between(bench.rows, from.$2, to.$2)) (id, key),
    };
  }

  Future<void> press(_Cell cell, {bool ctrl = false, bool shift = false}) =>
      bench.tap(bench.rows.indexOf(cell.$2), cell.$1, ctrl: ctrl, shift: shift);

  /// One random step; returns what it was.
  Future<String> step() async {
    final cell = (_any(_shownIds), _any(bench.rows));
    final (id, key) = cell;
    final takes = !bench.disabled.contains(key);
    switch (random.nextInt(20)) {
      case 0 || 1 || 2:
        await press(cell);
        if (takes) {
          _select(only: {cell});
          open = (cell, {});
        }
        return 'press $cell';
      case 3 || 4:
        final waits = bench.range.ranges.any(_waits);
        await press(cell, ctrl: true);
        if (takes) _toggle(cell, waits: waits);
        return 'Ctrl press $cell';
      case 5 || 6 || 7 || 8 when open != null && takes:
        final (from, beside) = open!;
        await press(cell, shift: true);
        cells = {...beside, ..._block(from, cell)};
        return 'Shift press $cell from $from';
      case 9 when away.isEmpty:
        await bench.tapHeader(id);
        final alone = cells.isEmpty && setEquals(columns, {id});
        _select(whole: {if (!alone) id});
        return 'press header $id';
      case 10:
        await bench.tapHeader(id, ctrl: true);
        if (columns.remove(id)) {
          cells.removeWhere((c) => c.$1 == id);
          away.removeWhere((c) => c.$1 == id);
        } else {
          columns.add(id);
        }
        open = null;
        return 'Ctrl press header $id';
      case 11:
        await bench.tap(bench.rows.indexOf(key), 'select');
        if (takes) _select();
        return 'tick $key';
      case 12:
        await bench.tapHeader('select');
        if (_enabled.isNotEmpty) _select();
        return 'tick all';
      case 13:
        await bench.key(LogicalKeyboardKey.escape);
        final left = bench.range.ranges.toList();
        expect(left.length, lessThan(2), reason: 'Escape leaves one cell');
        final kept = _held;
        final waiting = {
          ...away,
          for (final id in columns.difference({...bench.ids}))
            for (final key in bench.rows) (id, key),
        };
        _select(only: kept);
        // The one cell may be in a row or a column that is away.
        if (left.isNotEmpty && kept.isEmpty) away = {...waiting};
        return 'Escape';
      default:
        return _change();
    }
  }

  /// Whether [range] shows nothing until its row or column is back.
  bool _waits(MzCellRange range) =>
      range.anchorRow < 0 || !bench.ids.contains(range.anchorColumn);

  void _toggle(_Cell cell, {required bool waits}) {
    if (!columns.contains(cell.$1) && !cells.contains(cell)) {
      open = (cell, {...cells});
      cells.add(cell);
      return;
    }
    // The last cell stays, but not for one that waits or is hidden.
    if (cells.length + columns.length == 1 && columns.isEmpty && !waits) return;
    if (columns.remove(cell.$1)) {
      cells.addAll([for (final key in bench.rows) (cell.$1, key)]);
    }
    cells.remove(cell);
    open = null;
  }

  // The rows or the columns change under the selection.
  Future<String> _change() async {
    final ticks = {...bench.ticked.keys};
    final (before, held) = (bench.rows, cells);
    final hadRange = bench.range.ranges.isNotEmpty;
    final rows = [...before];
    // The columns that may lose or get back cells with this change.
    var ids = <String>{};
    final String what;
    switch (random.nextInt(12)) {
      case 0:
        rows.shuffle(random);
        what = 'sorted: $rows';
      case 1:
        rows.insert(random.nextInt(rows.length + 1), _next++);
        what = 'a row arrived: $rows';
      case 2 when rows.length > 3:
        final key = _any(rows);
        rows.remove(key);
        _filtered.add(key);
        what = 'a row went: $rows';
      case 3 when _filtered.isNotEmpty:
        final key = _filtered.removeAt(random.nextInt(_filtered.length));
        rows.insert(random.nextInt(rows.length + 1), key);
        what = 'row $key came back: $rows';
      case 4:
        final key = _any(rows);
        rows
          ..remove(key)
          ..insert(random.nextInt(rows.length + 1), key);
        what = 'row $key moved: $rows';
      case 5:
        final id = _any(bench.ids);
        final ids = [...bench.ids]..remove(id);
        bench.ids = ids..insert(random.nextInt(ids.length + 1), id);
        what = 'column $id moved: $ids';
      case 6 when _shownIds.length > 2 || bench.hidden.isNotEmpty:
        bench.hidden = bench.hidden.isEmpty ? {_any(_shownIds)} : {};
        what = 'hidden: ${bench.hidden}';
      case 7:
        final gone = [..._columns]..removeWhere(bench.ids.contains);
        if (gone.isEmpty) {
          ids = {...(bench.ids.toList()..shuffle(random)).take(2)};
          bench.ids = [
            for (final id in bench.ids)
              if (!ids.contains(id)) id,
          ];
          if (_shownIds.isEmpty) bench.hidden = {};
        } else {
          ids = {...gone};
          bench.ids = [...bench.ids];
          for (final id in gone) {
            bench.ids.insert(random.nextInt(bench.ids.length + 1), id);
          }
        }
        what = 'columns ${bench.ids}';
      case 8 || 9 || 10:
        final at = random.nextInt(rows.length);
        final other = random.nextInt(rows.length);
        final key = rows[at];
        rows[at] = rows[other];
        rows[other] = key;
        what = 'two rows changed places: $rows';
      default:
        final key = _any(rows);
        bench.disabled = {...bench.disabled};
        if (!bench.disabled.remove(key)) bench.disabled.add(key);
        what = 'disabled: ${bench.disabled}';
    }
    bench.rows = rows;
    await bench.refresh();
    await tester.pump();
    cells = _held;
    final got = cells.difference(held);
    expect(got.difference(away), isEmpty, reason: '$what\nnever selected');
    final lost = held.difference(cells);
    if (listEquals(rows, before)) {
      bool stays(_Cell cell) => !ids.contains(cell.$1);
      expect({...got, ...lost}.where(stays), isEmpty, reason: '$what\nlost');
    } else {
      expect(
        lost.where((cell) => _staysIn(rows, before, held, cell)),
        isEmpty,
        reason: '$what\nlost of rows that stayed together',
      );
    }
    away = {...away, ...lost}.difference(cells);
    open = null;
    expect(bench.range.ranges.isNotEmpty, hadRange, reason: '$what\nthe range');
    expect(bench.ticked.keys, ticks, reason: '$what\nthe ticks');
    return what;
  }

  // Whether the rows selected around [cell] in its column, one after the other
  // [before], are so in [rows] too: then a range of them has no reason to end.
  static bool _staysIn(
    List<Object> rows,
    List<Object> before,
    Set<_Cell> held,
    _Cell cell,
  ) {
    var first = before.indexOf(cell.$2);
    var last = first;
    while (first > 0 && held.contains((cell.$1, before[first - 1]))) {
      first--;
    }
    while (last + 1 < before.length &&
        held.contains((cell.$1, before[last + 1]))) {
      last++;
    }
    final run = before.sublist(first, last + 1);
    final at = rows.indexOf(run.first);
    return at >= 0 &&
        at + run.length <= rows.length &&
        listEquals(rows.sublist(at, at + run.length), run);
  }

  /// Checks that the selected cells show, and that the commands take what
  /// shows.
  Future<void> check(String log) async {
    final shown = bench.shown;
    expect(shown, _expected, reason: '$log\nshown');
    expect(_held, cells, reason: '$log\nthe ranges');
    expect(_headerBox(), switch ((
      _enabled.where(bench.ticked.contains).length,
      _enabled.length,
    )) {
      (0, _) => isFalse,
      (final some, final all) => some == all ? isTrue : isNull,
    }, reason: '$log\nthe header box');
    final text = await bench.copy();
    final copied = {
      for (final cell in (text ?? '').split(RegExp(r'[\n|]')))
        if (cell.isNotEmpty) cell,
    };
    if (!bench.range.isEmpty) {
      expect(copied, shown, reason: '$log\ncopy');
    } else if (_ticked.isNotEmpty) {
      expect(copied, _ticked, reason: '$log\ncopy of the ticked rows');
    }
    expect(await bench.cut(), copied, reason: '$log\ncut');
    expect(await bench.delete(), copied, reason: '$log\nDelete');
    if (!bench.range.isEmpty) {
      final pasted = await bench.paste('v');
      expect({...pasted.keys}, shown, reason: '$log\npaste');
    }
  }

  bool? _headerBox() => tester
      .widget<MzSelectAllCheckboxScope>(find.byType(MzSelectAllCheckboxScope))
      .value;
}

void main() {
  for (final seed in fuzzSeeds(40)) {
    testWidgets('seed $seed: what shows selected is what each command takes', (
      tester,
    ) async {
      final run = _Run(tester, seed);
      await run.bench.pump(
        selection: run.bench.both,
        trigger: MzEditTrigger.manual,
      );
      // The keys are the table's from here on.
      await run.press(('a', 0));
      run._select(only: {('a', 0)});
      final log = StringBuffer('seed $seed');
      for (var i = 0; i < 30; i++) {
        log.write('\n$i ${await run.step()}');
        printOnFailure('${run.bench.range.ranges}');
        await run.check('$log');
      }
    });
  }
}
