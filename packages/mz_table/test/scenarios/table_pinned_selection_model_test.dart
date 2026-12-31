import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/fuzz_seeds.dart';
import '../support/selection_bench.dart';

// The selection against a plain set of cells while a narrow table releases
// pinned columns into its body: random pins, budgets, widths, moved and hidden
// columns, presses and Ctrl+A. The cells between two presses are those the
// table draws between them, no change of the columns adds or loses one, and
// every command takes them.

const _columns = ['a', 'b', 'c', 'd', 'e'];
const _pins = <MzColumnPin>[
  MzColumnPin.none,
  MzColumnPin.leading,
  MzColumnPin.trailing,
  MzColumnPin.leadingScrollArea,
  MzColumnPin.trailingScrollArea,
];

class _Run {
  _Run(this.tester, int seed)
    : random = Random(seed),
      bench = SelectionBench(tester, columns: _columns) {
    bench
      ..direction = random.nextBool() ? TextDirection.ltr : TextDirection.rtl
      ..budget = _any([
        null,
        const MzPinBudget(maxLeading: MzPinExtent.pixels(100)),
        const MzPinBudget(maxTrailing: MzPinExtent.pixels(100)),
        const MzPinBudget(minBody: MzPinExtent.pixels(200)),
      ])
      ..width = _any(_widths);
    _pin();
  }

  static const _widths = <double>[260, 340, 420, 500];

  final WidgetTester tester;
  final Random random;
  final SelectionBench bench;

  /// The selected cells.
  Set<String> cells = {};

  /// Where Shift starts and what lies beside its block; null where the last
  /// step left that to the table.
  ((String, int), Set<String>)? open;

  T _any<T>(List<T> of) => of[random.nextInt(of.length)];

  void _pin() => bench.pins = {
    for (final id in _columns)
      if (random.nextInt(3) > 0) id: _any(_pins),
  };

  Set<String> _block((String, int) from, (String, int) to) {
    final order = bench.drawn;
    final (a, b) = (order.indexOf(from.$1), order.indexOf(to.$1));
    return {
      for (final id in order.sublist(min(a, b), max(a, b) + 1))
        for (var i = min(from.$2, to.$2); i <= max(from.$2, to.$2); i++)
          '$id$i',
    };
  }

  /// A cell that a press can reach.
  (String, int) get _pressable => (
    _any([
      for (final id in bench.drawn)
        if ((bench.controller.client!.cellRect(0, id)?.width ?? 0) > 8) id,
    ]),
    random.nextInt(bench.rows.length),
  );

  /// The selected cells of the columns that are laid out. A scroll area that is
  /// too narrow for its columns lays out those near what it shows.
  Set<String> get _laidOut {
    final client = bench.controller.client!;
    return {
      for (final cell in cells)
        if (client.cellRect(0, cell[0], clipped: false) != null) cell,
    };
  }

  Future<void> press((String, int) cell) async {
    await bench.tap(cell.$2, cell.$1);
    cells = {'${cell.$1}${cell.$2}'};
    open = (cell, {});
  }

  /// One random step; returns what it was.
  Future<String> step() async {
    final cell = _pressable;
    final key = '${cell.$1}${cell.$2}';
    switch (random.nextInt(11)) {
      case 0 || 1:
        await press(cell);
        return 'press $key';
      case 2 || 3 || 4 when open != null:
        final (from, beside) = open!;
        await bench.tap(cell.$2, cell.$1, shift: true);
        cells = {...beside, ..._block(from, cell)};
        return 'Shift press $key from $from';
      case 5 || 6 when cells.length > 1:
        await bench.tap(cell.$2, cell.$1, ctrl: true);
        if (cells.remove(key)) {
          open = null;
        } else {
          open = (cell, {...cells});
          cells.add(key);
        }
        return 'Ctrl press $key';
      case 7:
        await bench.key(LogicalKeyboardKey.keyA, ctrl: true);
        cells = _block((bench.drawn.first, 0), (bench.drawn.last, 5));
        open = null;
        return 'Ctrl+A';
      case 8:
        bench.width = _any(_widths);
        return _change('width ${bench.width}');
      case 9:
        final hidden = _any(_columns);
        bench.hidden = {hidden};
        await bench.refresh();
        await tester.pump();
        expect(bench.shown, {
          for (final cell in _laidOut)
            if (cell[0] != hidden) cell,
        }, reason: '$hidden hidden');
        bench.hidden = {};
        return _change('$hidden hidden and back');
      default:
        if (random.nextBool()) {
          _pin();
        } else {
          bench.ids = [..._columns]..shuffle(random);
        }
        return _change('columns ${bench.ids}, pins ${bench.pins}');
    }
  }

  Future<String> _change(String what) async {
    await bench.refresh();
    // A range that came apart is told after its frame.
    await tester.pump();
    open = null;
    return what;
  }

  Future<void> check(String log) async {
    final order = bench.drawn;
    expect(bench.shown, _laidOut, reason: '$log\nshown of $order');
    final selected = bench.keysOf(bench.controller.selectedCells());
    expect(selected.toSet(), cells, reason: '$log\nselectedCells');
    final lines = [
      for (final line in (await bench.copy())!.split('\n')) line.split('|'),
    ];
    final columns = order.where((id) => cells.any((cell) => cell[0] == id));
    expect(
      {
        for (final line in lines)
          for (final cell in line)
            if (cell.isNotEmpty) cell,
      },
      cells,
      reason: '$log\ncopy of $order',
    );
    for (final line in lines) {
      expect(
        [for (final cell in line) cell.replaceAll(RegExp(r'\d'), '')],
        [for (final id in columns) anyOf('', id)],
        reason: '$log\ncopied in the order $order',
      );
    }
    expect(await bench.cut(), cells, reason: '$log\ncut');
    expect(await bench.delete(), cells, reason: '$log\nDelete');
  }
}

void main() {
  for (final seed in fuzzSeeds(40)) {
    testWidgets('seed $seed: what shows selected among released pins is what '
        'each command takes', (tester) async {
      final run = _Run(tester, seed);
      await run.bench.pump(trigger: MzEditTrigger.manual);
      final log = StringBuffer(
        'seed $seed, ${run.bench.budget}, pins ${run.bench.pins}',
      );
      await run.press(run._pressable);
      for (var i = 0; i < 15; i++) {
        log.write('\n$i ${await run.step()}');
        printOnFailure('${run.bench.range.ranges}');
        await run.check('$log');
      }
    });
  }
}
