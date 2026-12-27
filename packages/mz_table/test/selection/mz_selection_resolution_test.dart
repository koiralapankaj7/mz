import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/selection/mz_selection_resolution.dart';

import '../support/fuzz_seeds.dart';
import '../support/selection_bench.dart';

// The one answer to "which cells does a command take" (MzSelectionResolution),
// first by itself, then as every command of a table reads it.

MzSelectionResolution _resolve(
  Iterable<MzCellRange> ranges, {
  int rowCount = 6,
  Set<int> disabled = const {},
  Set<String> locked = const {},
}) {
  final plan = MzColumnPlan([
    for (final id in ['a', 'b', 'c', 'd'])
      MzColumn(
        id: id,
        actions: locked.contains(id) ? const {} : MzColumnAction.defaults,
      ),
  ]);
  return MzSelectionResolution(
    ranges,
    leaves: plan.displayLeaves,
    delegate: MzTableBuilderDelegate(
      rowCount: rowCount,
      isRowEnabled: (i) => !disabled.contains(i),
    ),
    plan: plan,
  );
}

void main() {
  group('blocks', () {
    test('hold each cell of overlapping ranges once', () {
      final cells = _resolve(const [
        MzCellRange(0, 'a', 2, 'b'),
        MzCellRange(1, 'b', 3, 'd'),
      ]);
      expect(
        [
          for (final (:top, :bottom, :columns) in cells.blocks)
            (top, bottom, '$columns'),
        ],
        [(0, 0, '[0, 1]'), (1, 2, '[0, 1, 2, 3]'), (3, 3, '[1, 2, 3]')],
      );
    });

    test('join rows with the same columns', () {
      final cells = _resolve(const [
        MzCellRange.cell(2, 'a'),
        MzCellRange.cell(1, 'a'),
        MzCellRange.cell(4, 'a'),
      ]);
      expect(
        [for (final (:top, :bottom, columns: _) in cells.blocks) (top, bottom)],
        [(1, 2), (4, 4)],
      );
    });

    test('leave out a column the user may not select and a disabled row', () {
      final cells = _resolve(
        const [MzCellRange(0, 'a', 2, 'c')],
        disabled: {1},
        locked: {'b'},
      );
      expect(mzRangesOf(cells.taken, cells.leaves), const [
        MzCellRange.cell(0, 'a'),
        MzCellRange.cell(0, 'c'),
        MzCellRange.cell(2, 'a'),
        MzCellRange.cell(2, 'c'),
      ]);
      expect(cells.contains(0, 'a'), isTrue);
      expect(cells.contains(0, 'b'), isFalse);
      expect(cells.contains(1, 'a'), isFalse);
      expect(cells.contains(2, null), isTrue);
      expect(cells.contains(1, null), isFalse);
    });

    test('are empty for ranges that show nothing', () {
      expect(_resolve(const []).isEmpty, isTrue);
      expect(_resolve(const [MzCellRange.cell(9, 'a')]).isEmpty, isTrue);
      expect(_resolve(const [MzCellRange.cell(1, 'x')]).isEmpty, isTrue);
      expect(
        _resolve(const [MzCellRange.cell(1, 'a')], disabled: {1}).isEmpty,
        isTrue,
      );
    });

    test('of ticked rows are all their cells', () {
      for (final ticked in const [
        MzSelectedRows({3, 0, 1, 9}),
        MzSelectedRows.allExcept({2, 4, 5}),
      ]) {
        final plan = MzColumnPlan(const [MzColumn(id: 'a'), MzColumn(id: 'b')]);
        final cells = MzSelectionResolution(
          const [],
          ticked: ticked,
          leaves: plan.displayLeaves,
          delegate: const MzTableBuilderDelegate(rowCount: 6),
          plan: plan,
        );
        expect(mzRangesOf(cells.taken, cells.leaves), const [
          MzCellRange(0, 'a', 1, 'b'),
          MzCellRange(3, 'a', 3, 'b'),
        ]);
      }
    });
  });

  group('the target', () {
    testWidgets('is the clicked cell, not its ticked row', (tester) async {
      final b = SelectionBench(tester);
      await b.pump(selection: () => b.both(onTap: MzRowClickSelect.desktop));
      await b.tap(4, 'b');
      expect(b.ticked.keys, {4});
      expect(await b.copy(), 'b4');
      expect(await b.delete(), {'b4'});
    });

    testWidgets('is that cell still after Escape', (tester) async {
      final b = SelectionBench(tester);
      await b.pump(selection: () => b.both(onTap: MzRowClickSelect.desktop));
      await b.tap(4, 'b');
      await b.key(LogicalKeyboardKey.arrowDown, shift: true);
      await b.key(LogicalKeyboardKey.escape);
      expect(await b.delete(), {'b5'});
      await b.key(LogicalKeyboardKey.escape);
      expect(await b.delete(), {'b5'});
    });

    for (final (name, tick)
        in <(String, Future<void> Function(SelectionBench))>[
          ('the header box', (b) => b.tapHeader('select')),
          ('Ctrl+A', (b) => b.key(LogicalKeyboardKey.keyA, ctrl: true)),
        ]) {
      testWidgets('is every row after $name', (tester) async {
        final b = SelectionBench(tester, rows: [0, 1, 2]);
        await b.pump(selection: b.both);
        await b.tap(1, 'a');
        await tick(b);
        expect(b.range.isEmpty, isTrue);
        expect(await b.copy(), 'a0|b0|c0\na1|b1|c1\na2|b2|c2');
      });
    }

    testWidgets('is the rows ticked last, by Space or the checkbox', (
      tester,
    ) async {
      final b = SelectionBench(tester);
      await b.pump(selection: b.both);
      await b.tap(1, 'a');
      await b.key(LogicalKeyboardKey.space);
      expect(b.ticked.keys, {1});
      expect(await b.copy(), 'a1|b1|c1');
      await b.tap(4, 'b');
      expect(await b.copy(), 'b4');
      await b.tap(2, 'select');
      expect(await b.copy(), 'a1|b1|c1\na2|b2|c2');
      expect((await b.paste('v')).keys, {'a1'});
    });

    testWidgets('is no cell of rows unticked again', (tester) async {
      final b = SelectionBench(tester);
      await b.pump(selection: b.both);
      await b.tap(4, 'b');
      await b.tap(1, 'select');
      await b.tap(1, 'select');
      expect(b.ticked.isEmpty, isTrue);
      expect(b.shown, isEmpty);
      // The focus is on the checkbox, which holds nothing to copy.
      expect(await b.copy(), isNull);
      await b.key(LogicalKeyboardKey.arrowRight);
      expect(await b.copy(), 'a1');
    });

    testWidgets('is nothing for a selected row that went, not the ticks', (
      tester,
    ) async {
      final b = SelectionBench(tester)..ticked = const MzSelectedRows({1, 2});
      await b.pump(selection: b.both);
      await b.tap(4, 'b');
      b.rows = [0, 1, 2, 3, 5];
      await b.refresh();
      expect(await b.delete(), isEmpty);
      b.rows = [4, 0, 1, 2, 3, 5];
      await b.refresh();
      expect(await b.delete(), {'b4'});
    });

    testWidgets('is no cell of ticked rows that are not shown', (tester) async {
      final b = SelectionBench(tester)..ticked = const MzSelectedRows({9});
      await b.pump(selection: b.both);
      await b.tap(1, 'select');
      await b.tap(1, 'select');
      expect(b.ticked.keys, {9});
      expect(await b.copy(), isNull);
      expect(await b.cut(), isEmpty);
      expect(await b.delete(), isEmpty);
      expect(await b.paste('v'), isEmpty);
    });

    testWidgets('of a paste is the focused cell where no cells are selected', (
      tester,
    ) async {
      final b = SelectionBench(tester);
      await b.pump(selection: b.rowsAlone);
      await b.tap(3, 'b');
      expect(b.ticked.keys, {3});
      expect(await b.copy(), 'a3|b3|c3');
      expect(await b.paste('v'), {'b3': 'v'});

      // Cells selected in code are cells like any other.
      b.range.setRange(const MzCellRange(0, 'a', 1, 'b'));
      await tester.pump();
      expect(b.shown, {'a0', 'b0', 'a1', 'b1'});
      expect(await b.delete(), b.shown);
      expect((await b.paste('v')).keys.toSet(), b.shown);
    });

    testWidgets('ignores commands when the keys reach a group row', (
      tester,
    ) async {
      final b = SelectionBench(tester, rows: [0, 'g', 1])
        ..ticked = const MzSelectedRows({1});
      await b.pump(selection: b.both);
      await b.tap(0, 'b');
      await b.key(LogicalKeyboardKey.arrowDown);
      expect(b.controller.cursor.value?.row, 1);
      expect(b.shown, {'b0'});
      expect(await b.delete(), isEmpty);
      expect(await b.copy(), isNull);
    });

    testWidgets('is the focused row in row focus', (tester) async {
      final b = SelectionBench(tester);
      await b.pump(rowFocus: true);
      await b.tap(2, 'b');
      expect(await b.copy(), 'a2|b2|c2');
    });
  });

  group('several ranges', () {
    testWidgets('a column and a cell picked with Ctrl clear as they show', (
      tester,
    ) async {
      final b = SelectionBench(tester);
      await b.pump();
      await b.tapHeader('b');
      await b.tap(2, 'c', ctrl: true);
      expect(b.shown, {'c2', for (var i = 0; i < 6; i++) 'b$i'});
      expect(await b.delete(), b.shown);
    });

    testWidgets('a column selected in code is copied', (tester) async {
      final b = SelectionBench(tester);
      await b.pump();
      await b.tap(0, 'a');
      b.range.setRange(const MzCellRange.column('b'));
      await tester.pump();
      expect(b.shown, {for (var i = 0; i < 6; i++) 'b$i'});
      expect(await b.copy(), 'b0\nb1\nb2\nb3\nb4\nb5');
    });

    testWidgets('that overlap copy each cell once', (tester) async {
      final b = SelectionBench(tester);
      await b.pump();
      await b.tap(0, 'a');
      b.range.setRanges(const [
        MzCellRange(0, 'a', 2, 'a'),
        MzCellRange(1, 'a', 3, 'a'),
      ]);
      expect(await b.copy(), 'a0\na1\na2\na3');
    });

    testWidgets('copy as one grid; pasting it leaves the holes alone', (
      tester,
    ) async {
      final b = SelectionBench(tester);
      await b.pump();
      await b.tap(0, 'a');
      await b.tap(1, 'b', ctrl: true);
      expect(await b.copy(), 'a0|\n|b1');
      final text = b.clip.text!;
      await b.tap(3, 'b');
      expect(await b.paste(text), {'b3': 'a0', 'c4': 'b1'});
      // Another application's text has no holes, only empty cells.
      await b.key(LogicalKeyboardKey.escape);
      expect(await b.paste('x\t\n\ty'), {
        'b3': 'x',
        'c3': '',
        'b4': '',
        'c4': 'y',
      });
    });

    testWidgets('take one pasted value into each cell, a block at the first', (
      tester,
    ) async {
      final b = SelectionBench(tester);
      await b.pump();
      await b.tap(1, 'a');
      await b.tap(3, 'c', ctrl: true);
      final ranges = b.range.ranges;
      expect(await b.paste('v'), {'a1': 'v', 'c3': 'v'});
      expect(b.range.ranges, ranges);
      expect(await b.paste('v\tw'), {'a1': 'v', 'b1': 'w'});
      expect(b.range.ranges, const [MzCellRange(1, 'a', 1, 'b')]);
    });

    testWidgets('far apart refuse a copy and say so', (tester) async {
      final b = SelectionBench(
        tester,
        rows: [for (var i = 0; i < 400; i++) i],
        columns: [for (var c = 0; c < 80; c++) 'c$c'],
      );
      await b.pump();
      await b.tap(0, 'c0');
      b.range.setRanges([
        for (var i = 0; i < 400; i++) MzCellRange.cell(i, 'c${i % 80}'),
      ]);
      expect(await b.copy(), isNull);
      await tester.pump();
      expect(
        find.text("This can't be done on several selections"),
        findsOneWidget,
      );
      expect(await b.cut(), isEmpty);
      expect(await b.delete(), hasLength(400));
      await b.key(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        find.text("This can't be done on several selections"),
        findsNothing,
      );
    });

    testWidgets('give way to a whole column by Ctrl+Space', (tester) async {
      final b = SelectionBench(tester);
      await b.pump();
      await b.tap(4, 'c');
      await b.tap(1, 'b', ctrl: true);
      await b.key(LogicalKeyboardKey.space, ctrl: true);
      expect(b.range.ranges, const [MzCellRange.column('b')]);
      expect(await b.copy(), 'b0\nb1\nb2\nb3\nb4\nb5');
    });

    testWidgets('give way to one range over all cells by Ctrl+A', (
      tester,
    ) async {
      final b = SelectionBench(tester, rows: [0, 1]);
      await b.pump();
      await b.tapHeader('b');
      await b.key(LogicalKeyboardKey.keyA, ctrl: true);
      expect(b.range.ranges, hasLength(1));
      expect(await b.copy(), 'a0|b0|c0\na1|b1|c1');
    });

    testWidgets('fill nothing; one range fills its columns at once', (
      tester,
    ) async {
      final b = SelectionBench(tester)..locked = {'b'};
      await b.pump();
      await b.tap(0, 'a');
      b.range.setRanges(const [
        MzCellRange(0, 'a', 2, 'a'),
        MzCellRange(0, 'c', 2, 'c'),
      ]);
      await b.key(LogicalKeyboardKey.keyD, ctrl: true);
      expect(b.fills, isEmpty);
      b.range.setRange(const MzCellRange(0, 'a', 2, 'c'));
      await b.key(LogicalKeyboardKey.keyD, ctrl: true);
      final fill = b.fills.single;
      expect(fill.target, const MzCellRange(0, 'a', 2, 'c'));
      expect(fill.targetColumns, ['a', 'c']);
    });
  });

  group('a merged cell', () {
    late SelectionBench b;

    // Row 2 shows b over b and c.
    Future<void> pump(WidgetTester tester) {
      b = SelectionBench(tester, columns: ['a', 'b', 'c', 'd'])
        ..spans = {'b2': 2};
      return b.pump();
    }

    testWidgets('is one cell, at the column it starts in', (tester) async {
      await pump(tester);
      await b.tap(2, 'b');
      expect(b.shown, {'b2'});
      expect(await b.copy(), 'b2');
      expect(await b.paste('v'), {'b2': 'v'});
      expect(await b.cut(), {'b2'});
      expect(await b.delete(), {'b2'});
      expect(b.keysOf(b.controller.selectedCells()), ['b2']);
    });

    testWidgets('in a range over a column it covers is taken as it shows', (
      tester,
    ) async {
      await pump(tester);
      await b.tap(1, 'c');
      await b.tap(3, 'd', shift: true);
      expect(b.shown, {'c1', 'd1', 'b2', 'd2', 'c3', 'd3'});
      expect(await b.copy(), '|c1|d1\nb2||d2\n|c3|d3');
      expect(await b.delete(), b.shown);
      expect((await b.paste('v')).keys.toSet(), b.shown);
      await b.tap(2, 'b', ctrl: true);
      expect(b.shown, {'c1', 'd1', 'd2', 'c3', 'd3'});
      expect(await b.delete(), b.shown);
    });

    testWidgets('keeps what it covers as the cells are pasted over it', (
      tester,
    ) async {
      await pump(tester);
      await b.tap(1, 'b');
      await b.tap(2, 'd', shift: true);
      expect(await b.copy(), 'b1|c1|d1\nb2||d2');
      expect(await b.paste(b.clip.text!), {
        'b1': 'b1', 'c1': 'c1', 'd1': 'd1', //
        'b2': 'b2', 'd2': 'd2',
      });
      await b.tap(1, 'b');
      expect(await b.paste('x\ty\nz\tw'), {'b1': 'x', 'c1': 'y', 'b2': 'z'});
    });

    testWidgets('tells a fill what it covers', (tester) async {
      await pump(tester);
      await b.tap(1, 'b');
      await b.tap(3, 'c', shift: true);
      await b.key(LogicalKeyboardKey.keyD, ctrl: true);
      expect(b.fills.single.targetRows, [2, 3]);
      expect(b.fills.single.targetColumns, ['b', 'c']);
      expect(b.fills.single.covered, {(2, 'c')});
    });

    for (final seed in fuzzSeeds(30)) {
      testWidgets('is highlighted, copied, cleared and written alike among '
          'others (seed $seed)', (tester) async {
        final random = math.Random(seed);
        final ids = ['a', 'b', 'c', 'd', 'e'];
        b = SelectionBench(tester, columns: ids)
          ..spans = {
            for (final id in ids)
              for (final row in Iterable<int>.generate(6))
                if (random.nextInt(4) == 0) '$id$row': 2 + random.nextInt(2),
          }
          ..locked = {if (random.nextInt(3) == 0) ids[random.nextInt(5)]}
          ..disabled = {if (random.nextBool()) random.nextInt(6)}
          ..direction = random.nextBool() ? .ltr : .rtl;
        await b.pump();

        // The cell over each place of a row, as the spans say.
        final over = <String, String>{};
        for (var row = 0; row < 6; row++) {
          for (var at = 0; at < 5;) {
            final cell = '${ids[at]}$row';
            for (
              final end = math.min(5, at + (b.spans[cell] ?? 1));
              at < end;
              at++
            ) {
              over['${ids[at]}$row'] = cell;
            }
          }
        }
        bool taken(String cell) =>
            !b.disabled.contains(int.parse(cell[1])) &&
            !b.locked.contains(cell[0]);

        final first = over.values.firstWhere(taken);
        await b.tap(int.parse(first[1]), first[0]);
        String id() => ids[random.nextInt(5)];
        final ranges = [
          for (var i = 0; i <= random.nextInt(3); i++)
            MzCellRange(random.nextInt(6), id(), random.nextInt(6), id()),
        ];
        b.range.setRanges(ranges);
        await tester.pump();
        final shown = b.shown;
        final reason = 'seed $seed: $ranges, ${b.spans}';

        expect(shown.difference(over.values.toSet()), isEmpty, reason: reason);
        for (final place in b.cellsOf(ranges)) {
          final cell = over[place]!;
          if (!taken(cell) || !taken(place)) continue;
          expect(shown, contains(cell), reason: reason);
        }

        expect(await b.delete(), shown, reason: reason);
        expect((await b.paste('v')).keys.toSet(), shown, reason: reason);
        final lines = [
          for (final line in (await b.copy() ?? '').split('\n'))
            line.split('|'),
        ];
        expect(
          {
            for (final line in lines)
              for (final text in line)
                if (text.isNotEmpty) text,
          },
          shown,
          reason: reason,
        );
        for (var at = 0; at < lines.first.length; at++) {
          expect(
            {
              for (final line in lines)
                if (line[at].isNotEmpty) line[at][0],
            }.length,
            lessThan(2),
            reason: '$reason: one column at each place of $lines',
          );
        }
      });
    }
  });

  group('a range whose rows moved', () {
    late SelectionBench b;

    // Rows 1 to 4 of column b, made by a press and a Shift press.
    Future<void> select(WidgetTester tester) async {
      b = SelectionBench(tester, rows: [for (var i = 0; i < 8; i++) i]);
      await b.pump();
      await b.tap(1, 'b');
      await b.tap(4, 'b', shift: true);
      expect(b.shown, {'b1', 'b2', 'b3', 'b4'});
    }

    testWidgets('never takes a row that came between its ends for another', (
      tester,
    ) async {
      await select(tester);
      b.rows = [0, 1, 2, 7, 4, 5, 6, 3];
      await b.refresh();
      expect(b.shown, {'b1'});
      expect(await b.delete(), {'b1'});
      expect((await b.paste('v')).keys, ['b1']);
    });

    testWidgets('keeps them as they change places between its ends', (
      tester,
    ) async {
      await select(tester);
      b.rows = [7, 0, 1, 3, 2, 4, 5, 6];
      await b.refresh();
      expect(b.shown, {'b1', 'b2', 'b3', 'b4'});
      expect(await b.delete(), {'b1', 'b2', 'b3', 'b4'});
    });

    testWidgets('keeps them as one between its ends loads', (tester) async {
      b = SelectionBench(tester)..loading = {2};
      await b.pump();
      await b.tap(1, 'b');
      await b.tap(4, 'b', shift: true);
      b.loading = {};
      await b.refresh();
      expect(b.shown, {'b1', 'b2', 'b3', 'b4'});
      // It has its key from here on.
      b.rows = [0, 1, 5, 3, 4, 2];
      await b.refresh();
      expect(b.shown, {'b1'});
    });

    testWidgets('leaves the focus on the group row it went to', (tester) async {
      b = SelectionBench(tester, rows: ['g0', for (var i = 1; i < 6; i++) i]);
      await b.pump();
      await b.tap(1, 'b');
      await b.key(LogicalKeyboardKey.arrowUp);
      expect(b.controller.cursor.value?.row, 0);
      // The group closes and opens again.
      b.rows = ['g0'];
      await b.refresh();
      b.rows = ['g0', 5, 4, 3, 2, 1];
      await b.refresh();
      expect(b.shown, {'b1'});
      expect(b.controller.cursor.value?.row, 0);
      // The active range comes apart.
      b.range.setRange(const MzCellRange(1, 'b', 3, 'b'));
      await b.refresh();
      b.rows = ['g0', 1, 2, 3, 4, 5];
      await b.refresh();
      expect(b.shown, {'b5'});
      expect(b.controller.cursor.value?.row, 0);
    });

    testWidgets('reads a row once, as the range grows to it', (tester) async {
      b = SelectionBench(tester, rows: [for (var i = 0; i < 5000; i++) i]);
      await b.pump();
      await b.tap(1, 'b');
      b.range.setRange(const MzCellRange(1, 'b', 4000, 'b'));
      await b.refresh();
      b.keyReads = 0;
      await b.tap(8, 'b', shift: true);
      await b.tap(9, 'b', shift: true);
      expect(b.keyReads, lessThan(100));
    });

    testWidgets('reads no row as only the columns change', (tester) async {
      b = SelectionBench(tester, rows: [for (var i = 0; i < 5000; i++) i])
        ..dataVersion = 1;
      await b.pump();
      b.range.setRange(const MzCellRange(1, 'b', 4000, 'b'));
      await b.refresh();
      b
        ..keyReads = 0
        ..ids = ['a', 'c', 'b'];
      await b.refresh();
      expect(b.keyReads, lessThan(100));
    });
  });

  group('a range whose columns moved', () {
    testWidgets('takes no other column as its own come back apart', (
      tester,
    ) async {
      final b = SelectionBench(tester, columns: ['a', 'b', 'c', 'd']);
      await b.pump();
      await b.tap(0, 'a');
      await b.key(LogicalKeyboardKey.arrowRight, shift: true);
      expect(b.shown, {'a0', 'b0'});
      b.ids = ['c', 'd'];
      await b.refresh();
      expect(b.shown, isEmpty);
      b.ids = ['a', 'c', 'b', 'd'];
      await b.refresh();
      expect(b.shown, {'a0'});
      expect(await b.delete(), {'a0'});
    });

    testWidgets('copies its own columns in the shown order', (tester) async {
      final b = SelectionBench(tester, columns: ['a', 'b', 'c', 'd']);
      await b.pump();
      await b.tap(0, 'a');
      b.range.setRange(const MzCellRange(0, 'a', 1, 'c'));
      await tester.pump();
      b.ids = ['b', 'd', 'a', 'c'];
      await b.refresh();
      expect(b.shown, {'a0', 'b0', 'c0', 'a1', 'b1', 'c1'});
      expect(await b.copy(), 'b0|a0|c0\nb1|a1|c1');
    });

    testWidgets(
      'takes a pasted value into each of them, a block at its first',
      (tester) async {
        final b = SelectionBench(tester, columns: ['a', 'b', 'c', 'd']);
        await b.pump();
        await b.tap(0, 'a');
        await b.key(LogicalKeyboardKey.arrowRight, shift: true);
        b.ids = ['a', 'c', 'd', 'b'];
        await b.refresh();
        expect(await b.paste('v'), {'a0': 'v', 'b0': 'v'});
        expect(await b.delete(), {'a0', 'b0'});
      },
    );

    for (final rowsToo in [false, true]) {
      testWidgets('keeps them when code made it in the same frame'
          '${rowsToo ? ', the rows new too' : ''}', (tester) async {
        final b = SelectionBench(tester, columns: ['a', 'b', 'c', 'd']);
        await b.pump();
        await b.tap(3, 'd');
        b.range.setRange(const MzCellRange(0, 'a', 1, 'c'));
        b.ids = ['b', 'd', 'a', 'c'];
        if (rowsToo) b.rows = [7, 8, 9];
        await b.refresh();
        final (first, second) = rowsToo ? (7, 8) : (0, 1);
        expect(b.shown, {
          for (final id in ['a', 'b', 'c'])
            for (final row in [first, second]) '$id$row',
        });
      });
    }

    testWidgets('goes on from the part its focus is in', (tester) async {
      final b = SelectionBench(tester, columns: ['a', 'b', 'c', 'd', 'e']);
      await b.pump();
      await b.tap(0, 'a');
      await b.key(LogicalKeyboardKey.arrowRight, shift: true);
      b.ids = ['a', 'c', 'd', 'b', 'e'];
      await b.refresh();
      await b.key(LogicalKeyboardKey.arrowRight, shift: true);
      expect(b.shown, {'a0', 'b0', 'e0'});
    });
  });

  group('pinned columns a narrow table releases into its body', () {
    // Declared c, e | a, b, d and drawn c | a, b, d, e.
    Future<SelectionBench> pump(
      WidgetTester tester, {
      double width = 440,
      MzPinBudget budget = const MzPinBudget(
        maxLeading: MzPinExtent.pixels(100),
      ),
      TextDirection direction = TextDirection.ltr,
    }) async {
      final b = SelectionBench(tester, columns: ['a', 'b', 'c', 'd', 'e'])
        ..pins = {'c': .leading, 'e': .leading}
        ..budget = budget
        ..width = width
        ..direction = direction;
      await b.pump();
      return b;
    }

    for (final direction in TextDirection.values) {
      testWidgets('every command takes the cells drawn between the ends '
          '(${direction.name})', (tester) async {
        final b = await pump(tester, direction: direction);
        expect(b.drawn, ['c', 'a', 'b', 'd', 'e']);
        await b.tap(1, 'c');
        await b.tap(1, 'b', shift: true);
        const cells = {'c1', 'a1', 'b1'};
        expect(b.shown, cells);
        expect(await b.copy(), 'c1|a1|b1');
        expect(await b.cut(), cells);
        expect(await b.delete(), cells);
        expect((await b.paste('v')).keys.toSet(), cells);
        expect(b.keysOf(b.controller.selectedCells()), ['c1', 'a1', 'b1']);
        await b.key(LogicalKeyboardKey.keyD, ctrl: true);
        expect(b.fills.single.targetRows, [1]);
        expect(b.fills.single.targetColumns, ['c', 'a', 'b']);
      });
    }

    testWidgets('Ctrl+A takes them all', (tester) async {
      final b = await pump(tester);
      await b.tap(0, 'c');
      await b.key(LogicalKeyboardKey.keyA, ctrl: true);
      expect((await b.copy())!.split('\n').first, 'c0|a0|b0|d0|e0');
      expect(await b.delete(), hasLength(30));
    });

    testWidgets('Ctrl+click takes out the one cell', (tester) async {
      final b = await pump(tester);
      await b.tap(1, 'c');
      await b.tap(1, 'e', shift: true);
      await b.tap(1, 'a', ctrl: true);
      const left = {'c1', 'b1', 'd1', 'e1'};
      expect(b.shown, left);
      expect(await b.delete(), left);
    });

    testWidgets('Ctrl+click on a header takes out the one column', (
      tester,
    ) async {
      final b = await pump(tester);
      await b.tapHeader('c');
      await b.tapHeader('b', shift: true);
      expect(b.changes.last.columns, {'c', 'a', 'b'});
      await b.tapHeader('a', ctrl: true);
      expect(b.changes.last.columns, {'c', 'b'});
      expect(b.shown.where((cell) => cell.endsWith('0')), ['c0', 'b0']);
    });

    testWidgets('a hidden end column keeps its place among them', (
      tester,
    ) async {
      final b = await pump(tester);
      await b.tap(1, 'b');
      await b.tap(1, 'd', shift: true);
      b.hidden = {'d'};
      await b.refresh();
      expect(b.shown, {'b1'});
      expect(await b.delete(), {'b1'});
      await b.key(LogicalKeyboardKey.arrowRight);
      expect(b.controller.cursor.value?.column, 'e');
    });

    testWidgets('a range keeps its columns as the width changes', (
      tester,
    ) async {
      final b = await pump(
        tester,
        width: 700,
        budget: const MzPinBudget(minBody: MzPinExtent.pixels(300)),
      );
      expect(b.drawn, ['c', 'e', 'a', 'b', 'd']);
      await b.tap(1, 'c');
      await b.tap(1, 'e', shift: true);
      var told = 0;
      b.range.addListener(() => told++);
      b.width = 420;
      await b.refresh();
      expect(b.drawn, ['c', 'a', 'b', 'd', 'e']);
      expect(b.shown, {'c1', 'e1'});
      expect(told, 1);
      expect(await b.delete(), {'c1', 'e1'});
      b.width = 700;
      await b.refresh();
      expect(b.shown, {'c1', 'e1'});
    });
  });

  group('selectedCells', () {
    testWidgets('are the cells a command takes, by row', (tester) async {
      final b = SelectionBench(tester, rows: [0, 'g', 2, 3, 4])
        ..disabled = {3}
        ..locked = {'b'};
      expect(b.controller.selectedCells(), isEmpty);
      await b.pump();
      expect(b.controller.selectedCells(), isEmpty);
      b.range.setRanges(const [
        MzCellRange(0, 'a', 3, 'c'),
        MzCellRange(2, 'c', 4, 'c'),
      ]);
      expect(
        [
          for (final (row, columns) in b.controller.selectedCells())
            (row, columns.join()),
        ],
        [(0, 'ac'), (2, 'ac'), (4, 'c')],
      );
    });

    testWidgets('listeners hear of a column hidden among them, once', (
      tester,
    ) async {
      final b = SelectionBench(tester);
      await b.pump();
      b.range.setRange(const MzCellRange(1, 'a', 1, 'c'));
      final told = <List<String>>[];
      b.range.addListener(
        () => told.add(b.keysOf(b.controller.selectedCells())),
      );
      b.hidden = {'b'};
      await b.refresh();
      await b.refresh();
      b.hidden = {};
      await b.refresh();
      expect(told, [
        ['a1', 'c1'],
        ['a1', 'b1', 'c1'],
      ]);
    });

    testWidgets('of a selection made before the table shows are told once it '
        'has its width', (tester) async {
      final b = SelectionBench(tester, columns: ['a', 'b', 'c', 'd', 'e'])
        ..pins = {'c': .leading, 'e': .leading}
        ..budget = const MzPinBudget(maxLeading: MzPinExtent.pixels(100))
        ..width = 440;
      final told = <List<String>>[];
      b.range
        ..setRange(const MzCellRange(1, 'c', 1, 'b'))
        ..addListener(
          () => told.add(b.keysOf(b.controller.selectedCells())),
        );
      await b.pump();
      expect(told, [
        ['c1', 'a1', 'b1'],
      ]);
    });

    testWidgets('of rows the table is about to show', (tester) async {
      final b = SelectionBench(tester);
      await b.pump();
      b.range.setRange(const MzCellRange.column('a'));
      const more = MzTableBuilderDelegate(rowCount: 8);
      expect(b.controller.selectedCells(), hasLength(6));
      expect(b.controller.selectedCells(rows: more), hasLength(8));
    });
  });

  group('disabled rows', () {
    for (final (name, take)
        in <(String, Future<Object?> Function(SelectionBench))>[
          ('cut', (b) => b.cut()),
          ('Delete', (b) => b.delete()),
          ('paste', (b) async => (await b.paste('v')).keys.toSet()),
          (
            'fill',
            (b) async {
              await b.key(LogicalKeyboardKey.keyD, ctrl: true);
              return {
                'a0',
                for (final f in b.fills)
                  for (final row in f.targetRows) 'a${b.rows[row]}',
              };
            },
          ),
        ]) {
      testWidgets('$name leaves them out, as a copy does', (tester) async {
        final b = SelectionBench(tester)..disabled = {1};
        await b.pump();
        await b.tap(0, 'a');
        b.range.setRange(const MzCellRange(0, 'a', 2, 'a'));
        expect(await b.copy(), 'a0\na2');
        expect(await take(b), {'a0', 'a2'});
        expect(b.shown, {'a0', 'a2'});
      });
    }

    testWidgets('a paste names the row of its first line', (tester) async {
      final b = SelectionBench(tester)..disabled = {0};
      await b.pump();
      await b.tap(2, 'a');
      b.range.setRange(const MzCellRange(0, 'a', 2, 'a'));
      expect(await b.paste('x\ny'), {'a1': 'x', 'a2': 'y'});
      expect((b.pastes.single.row, b.pastes.single.rowKey), (1, 1));
    });

    testWidgets('lines past the last enabled row are overflow', (tester) async {
      final b = SelectionBench(tester, rows: [0, 1, 2, 3, 4])..disabled = {4};
      await b.pump();
      await b.tap(3, 'a');
      expect(await b.paste('x\ny'), {'a3': 'x'});
      expect(b.pastes.single.overflow, [
        ['y'],
      ]);
    });

    testWidgets('lines never go into a group row', (tester) async {
      final b = SelectionBench(tester, rows: [0, 1, 'g']);
      await b.pump();
      await b.tap(1, 'a');
      expect(await b.paste('x\ny'), {'a1': 'x'});
      expect(b.pastes.single.overflow, hasLength(1));
    });

    testWidgets('a selection of any size is tiled over the enabled rows', (
      tester,
    ) async {
      final b =
          SelectionBench(tester, rows: [for (var i = 0; i < 100002; i++) i])
            ..disabled = {1}
            ..indexed = false;
      await b.pump();
      await b.tap(0, 'a');
      b.range.setRange(const MzCellRange(0, 'a', 100001, 'a'));
      b.clip.text = 'x';
      await b.key(LogicalKeyboardKey.keyV, ctrl: true);
      await tester.pump();
      final paste = b.pastes.single;
      expect(paste.targetRows, hasLength(100001));
      expect(paste.targetRows, isNot(contains(1)));
      expect(paste.values, hasLength(100001));
      expect(paste.overflow, isEmpty);
    });
  });

  group('a wait for the clipboard', () {
    testWidgets('a cut and a paste stay on their cells', (tester) async {
      final b = SelectionBench(tester);
      await b.pump();
      await b.tap(1, 'a');
      await b.key(LogicalKeyboardKey.arrowRight, shift: true);
      final answers = Completer<void>();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (!call.method.startsWith('Clipboard.')) return null;
          await answers.future;
          return call.method == 'Clipboard.getData' ? {'text': 'v'} : null;
        },
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(b.cuts, isEmpty);
      b
        ..rows = [5, 4, 3, 2, 1, 0]
        ..ids = ['a', 'c', 'b'];
      await b.refresh();
      answers.complete();
      await tester.pump();
      expect(b.cellsOf(b.cuts.single.ranges), {'a1', 'b1'});
      expect(b.pastes.single.targetColumns, ['a', 'b']);
      expect(b.pastes.single.targetRows, [4]);
    });
  });

  group('the context menu', () {
    Widget menu(BuildContext context, MzTableContextMenuDetails details) =>
        MzTableContextMenu(details: details);

    testWidgets('copies the ticked rows, opened on one of them', (
      tester,
    ) async {
      final b = SelectionBench(tester);
      await b.pump(selection: b.both, menu: menu);
      await b.tap(4, 'a');
      await b.tap(1, 'select');
      await b.tap(2, 'select');
      b.clip.text = null;
      await b.press(b.at(2, 'b'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy').first);
      await tester.pumpAndSettle();
      expect(b.clip.text, 'a1\tb1\tc1\na2\tb2\tc2');
    });

    testWidgets('selects the cell it opens on beside the selection', (
      tester,
    ) async {
      final b = SelectionBench(tester);
      await b.pump(menu: menu);
      await b.tap(1, 'a');
      await b.press(b.at(3, 'b'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy').first);
      await tester.pumpAndSettle();
      expect(b.clip.text, 'b3');
      expect(b.range.ranges, const [MzCellRange.cell(3, 'b')]);
    });
  });
}
