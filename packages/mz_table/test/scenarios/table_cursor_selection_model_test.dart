import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/fuzz_seeds.dart';
import '../support/selection_bench.dart';

// The cursor and the selection against a plain model: random presses, keys,
// edits that are taken, refused or given up, moves by code, and rows in a new
// order. A cursor that moves takes the selection with it, one that stays leaves
// it; after each step the commands take the cells of the model.

const _columns = ['a', 'b', 'c', 'd'];

const LogicalKeyboardKey _tab = LogicalKeyboardKey.tab;
const List<LogicalKeyboardKey> _arrows = [
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
];

typedef _Cell = (String column, Object row);

class _Run {
  _Run(this.tester, int seed)
    : random = Random(seed),
      bench = SelectionBench(tester, columns: _columns);

  final WidgetTester tester;
  final Random random;
  final SelectionBench bench;

  Set<_Cell> selected = {};

  /// The two ends of the range Shift goes on with.
  (_Cell, _Cell)? open;

  T _any<T>(List<T> of) => of[random.nextInt(of.length)];

  _Cell? get cursor => switch (bench.controller.cursor.value) {
    MzCellPosition(:final String column, :final Object rowKey) => (
      column,
      rowKey,
    ),
    _ => null,
  };

  void _take(_Cell cell) {
    if (bench.locked.contains(cell.$1)) return;
    selected = {cell};
    open = (cell, cell);
  }

  // What a step from [before] selects: the cell the cursor went to, else what
  // was selected.
  void _moved(_Cell? before) {
    if (cursor case final now? when now != before) _take(now);
  }

  Set<_Cell> _block(_Cell a, _Cell b) {
    (int, int) span(int i, int j) => i < j ? (i, j) : (j, i);
    final rows = bench.rows;
    final (top, bottom) = span(rows.indexOf(a.$2), rows.indexOf(b.$2));
    final (left, right) = span(_columns.indexOf(a.$1), _columns.indexOf(b.$1));
    return {
      for (final id in _columns.sublist(left, right + 1))
        for (final key in rows.sublist(top, bottom + 1)) (id, key),
    };
  }

  Future<void> press() async {
    final open = [
      for (final id in _columns)
        if (!bench.locked.contains(id)) id,
    ];
    final (row, column) = (random.nextInt(bench.rows.length), _any(open));
    await bench.tap(row, column);
    _take((column, bench.rows[row]));
  }

  Future<void> move() async {
    await bench.key(_any(_arrows));
    if (cursor case final now?) _take(now);
  }

  Future<void> extend() async {
    // Shift takes the column beside one that takes no selection.
    if (bench.locked.isNotEmpty) return;
    final from = cursor;
    await bench.key(_any(_arrows), shift: true);
    final to = cursor;
    if (from == null || to == null) return;
    // From any cell of the range it goes on at the end that moves.
    final start = switch (open) {
      (final start, final end) when _block(start, end).contains(from) => start,
      _ => from,
    };
    open = (start, to);
    selected = _block(start, to);
  }

  Future<void> edit() async {
    final at = cursor;
    if (at == null || bench.readOnly.contains(at.$1)) return;
    await bench.key(LogicalKeyboardKey.f2);
    if (!selected.contains(at)) _take(at);
    if (random.nextInt(3) == 0) {
      await _type('bad');
      await _any([_enter, () => bench.key(_tab)])();
      expect(cursor, at, reason: 'a refused value');
      if (random.nextBool()) return bench.key(LogicalKeyboardKey.escape);
    }
    await _type('good');
    await _any<Future<void> Function()>([
      _enter,
      () => bench.key(_tab),
      () => bench.key(_tab, shift: true),
      () => bench.key(LogicalKeyboardKey.escape),
    ])();
    _moved(at);
    // Tab goes on editing.
    if (bench.controller.cursor.value?.active ?? false) {
      await bench.key(LogicalKeyboardKey.escape);
    }
  }

  Future<void> _type(String text) async {
    await tester.enterText(find.byType(EditableText), text);
    await tester.pump();
  }

  Future<void> _enter() async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
  }

  // Code moves the cursor, also as the rows come in an order the table did not
  // build yet.
  Future<void> code() async {
    if (random.nextInt(3) == 0) _shuffle();
    final cell = (_any(_columns), _any(bench.rows));
    bench.controller.cursor.focusCell(
      bench.rows.indexOf(cell.$2),
      cell.$1,
      rowKey: cell.$2,
    );
    if (selected.isNotEmpty && !selected.contains(cell)) _take(cell);
    await bench.refresh();
  }

  Future<void> sort() {
    _shuffle();
    return bench.refresh();
  }

  void _shuffle() {
    // What a range keeps of rows that come apart is told elsewhere.
    if (selected.length < 2) bench.rows = [...bench.rows]..shuffle(random);
  }

  Future<void> check(String step) async {
    String name(_Cell cell) => '${cell.$1}${cell.$2}';
    final cells = selected.map(name).toSet();
    expect(bench.shown, cells, reason: step);
    if (cells.isEmpty) return;
    final offCell =
        (bench.controller.cursor.value?.isHeader ?? false) ||
        (cursor != null && bench.locked.contains(cursor!.$1));
    if (offCell) {
      expect(await bench.delete(), isEmpty, reason: step);
      expect(await bench.cut(), isEmpty, reason: step);
      expect(await bench.copy(), isNull, reason: step);
      expect(await bench.paste('x'), isEmpty, reason: step);
      return;
    }
    expect(await bench.delete(), cells, reason: step);
    expect(await bench.cut(), cells, reason: step);
    expect(
      (await bench.copy())?.split(RegExp(r'[|\n]')).toSet(),
      cells,
      reason: step,
    );
    if (cells.length == 1) {
      expect(await bench.paste('x'), {cells.single: 'x'}, reason: step);
    }
  }

  Future<void> run() async {
    if (random.nextBool()) bench.readOnly = {_any(_columns)};
    if (random.nextInt(3) == 0) bench.locked = {_any(_columns)};
    await bench.pump(
      editing: MzTableEditing(
        trigger: MzEditTrigger.manual,
        enterMove: _any(MzEnterMove.values),
        tabToEditable: random.nextBool(),
        validate: (_, _, value) => value == 'bad' ? 'no' : null,
      ),
    );
    final steps = {
      'press': press,
      'move': move,
      'extend': extend,
      'edit': edit,
      'code': code,
      'sort': sort,
    };
    final log = <String>['press'];
    await press();
    for (var i = 0; i < 25; i++) {
      final name = _any([...steps.keys, 'edit']);
      await steps[name]!();
      log.add('$name $cursor');
      await check(log.join(', '));
    }
  }
}

void main() {
  for (final seed in fuzzSeeds(40)) {
    testWidgets(
      'seed $seed: the commands take what the cursor goes to',
      (tester) => _Run(tester, seed).run(),
    );
  }
}
