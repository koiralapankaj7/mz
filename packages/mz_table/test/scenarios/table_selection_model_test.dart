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
// sorts, moves, hides, arriving rows and disabled rows. After each step the
// cells that show selected are those of the set, and every command takes them.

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

  /// The cells the user selected and did not take out again.
  Set<_Cell> cells = {};

  /// The columns the user selected whole, with the rows still to come.
  Set<String> columns = {};

  /// Those of them that rows on the move took out: what lay between the ends of
  /// a range no longer does. No change of the columns takes any out.
  Set<String> gone = {};

  /// Where Shift starts and what lies beside its block; null where the last
  /// step left that to the table.
  (_Cell, Set<_Cell>)? open;

  void _select({Set<_Cell>? only, Set<String> whole = const {}}) {
    cells = {...?only};
    columns = {...whole};
    gone = {};
    open = null;
  }

  Set<Object> get _enabled => {
    for (final key in bench.rows)
      if (!bench.disabled.contains(key)) key,
  };

  /// The selected cells there are to show.
  Set<String> get _expected => {
    for (final key in _enabled)
      for (final id in bench.ids)
        if (columns.contains(id) || cells.contains((id, key))) '$id$key',
  };

  Set<String> get _ticked => {
    for (final key in _enabled)
      if (bench.ticked.contains(key))
        for (final id in bench.ids) '$id$key',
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
    final cell = (_any(bench.ids), _any(bench.rows));
    final (id, key) = cell;
    final takes = !bench.disabled.contains(key);
    switch (random.nextInt(16)) {
      case 0 || 1 || 2:
        await press(cell);
        if (takes) {
          _select(only: {cell});
          open = (cell, {});
        }
        return 'press $cell';
      case 3 || 4:
        final held = bench.shown;
        await press(cell, ctrl: true);
        if (takes) _toggle(cell, held);
        return 'Ctrl press $cell';
      case 5 || 6 when open != null && takes:
        final (from, beside) = open!;
        await press(cell, shift: true);
        cells = {...beside, ..._block(from, cell)};
        return 'Shift press $cell from $from';
      case 7 when gone.isEmpty:
        await bench.tapHeader(id);
        final alone = cells.isEmpty && setEquals(columns, {id});
        _select(whole: {if (!alone) id});
        return 'press header $id';
      case 8 when gone.isEmpty:
        await bench.tapHeader(id, ctrl: true);
        if (columns.remove(id)) {
          cells.removeWhere((c) => c.$1 == id);
        } else {
          columns.add(id);
        }
        open = null;
        return 'Ctrl press header $id';
      case 9:
        await bench.tap(bench.rows.indexOf(key), 'select');
        if (takes) _select();
        return 'tick $key';
      case 10:
        await bench.tapHeader('select');
        if (_enabled.isNotEmpty) _select();
        return 'tick all';
      case 11:
        await bench.key(LogicalKeyboardKey.escape);
        final left = bench.range.ranges.toList();
        expect(left.length, lessThan(2), reason: 'Escape leaves one cell');
        _select(
          only: {
            for (final MzCellRange(:anchorRow, :anchorColumn) in left)
              if (anchorRow >= 0) ('$anchorColumn', bench.rows[anchorRow]),
          },
        );
        return 'Escape';
      default:
        return _change();
    }
  }

  void _toggle(_Cell cell, Set<String> held) {
    final (id, key) = cell;
    if (!held.contains('$id$key')) {
      open = (cell, {...cells});
      cells.add(cell);
      gone.remove('$id$key');
      return;
    }
    if (held.length == 1) return;
    if (columns.remove(id)) {
      cells.addAll([for (final key in bench.rows) (id, key)]);
    }
    cells.remove(cell);
    open = null;
  }

  // The rows or the columns change under the selection.
  Future<String> _change() async {
    final ticks = {...bench.ticked.keys};
    final before = bench.rows;
    final rows = [...before];
    final String what;
    switch (random.nextInt(7)) {
      case 0:
        rows.shuffle(random);
        what = 'sorted: $rows';
      case 1:
        rows.insert(random.nextInt(rows.length + 1), _next++);
        what = 'a row arrived: $rows';
      case 2 when rows.length > 3:
        rows.remove(_any(rows));
        what = 'a row went: $rows';
      case 3:
        final key = _any(rows);
        rows
          ..remove(key)
          ..insert(random.nextInt(rows.length + 1), key);
        what = 'row $key moved: $rows';
      case 4:
        final id = _any(bench.ids);
        final ids = [...bench.ids]..remove(id);
        bench.ids = ids..insert(random.nextInt(ids.length + 1), id);
        what = 'column $id moved: $ids';
      case 5:
        final hidden = [..._columns]..removeWhere(bench.ids.contains);
        bench.ids = hidden.isEmpty
            ? ([...bench.ids]..remove(_any(bench.ids)))
            : [...bench.ids, ...hidden];
        what = 'columns ${bench.ids}';
      default:
        final key = _any(rows);
        bench.disabled = {...bench.disabled};
        if (!bench.disabled.remove(key)) bench.disabled.add(key);
        what = 'disabled: ${bench.disabled}';
    }
    bench.rows = rows;
    await bench.refresh();
    await tester.pump();
    final lost = _expected.difference(bench.shown);
    final hidden = {
      for (final (id, key) in cells)
        if (!bench.ids.contains(id)) '$id$key',
    };
    if (listEquals(rows, before)) {
      expect(lost.difference(gone), isEmpty, reason: '$what\nlost');
      gone = {...lost, ...gone.intersection(hidden)};
    } else {
      // Of a hidden column it shows only later what the rows took out.
      gone = {...lost, ...hidden};
    }
    open = null;
    expect(bench.ticked.keys, ticks, reason: '$what\nthe ticks');
    return what;
  }

  /// Checks that the selected cells show, and that the commands take what
  /// shows.
  Future<void> check(String log) async {
    final shown = bench.shown;
    expect(shown, _expected.difference(gone), reason: '$log\nshown');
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
        await run.check('$log');
      }
    });
  }
}
