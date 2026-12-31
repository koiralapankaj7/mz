// What the commands take goes where the cursor goes: after every way to leave
// a cell the cell with the cursor is selected, and paste, Delete and copy act
// on it.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/selection_bench.dart';

const LogicalKeyboardKey _tab = LogicalKeyboardKey.tab;
const LogicalKeyboardKey _down = LogicalKeyboardKey.arrowDown;
const LogicalKeyboardKey _right = LogicalKeyboardKey.arrowRight;
const LogicalKeyboardKey _escape = LogicalKeyboardKey.escape;
const LogicalKeyboardKey _edit = LogicalKeyboardKey.f2;

void main() {
  late SelectionBench b;

  String? cursor() => switch (b.controller.cursor.value) {
    MzCellPosition(:final column, :final rowKey) => '$column$rowKey',
    null => null,
  };

  // The cursor is on [cell], and every command takes that cell and no other.
  Future<void> expectAlone(String cell) async {
    expect(cursor(), cell);
    expect(b.shown, {cell});
    expect(await b.copy(), cell);
    expect(await b.delete(), {cell});
    expect(await b.cut(), {cell});
    expect(await b.paste('x'), {cell: 'x'});
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(EditableText), text);
    await tester.pump();
  }

  // Enter in an editor.
  Future<void> enter(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
  }

  group('leaving an editor', () {
    testWidgets('Tab takes the next cell, Shift+Tab the one before', (
      tester,
    ) async {
      b = SelectionBench(tester);
      await b.pump(editing: const MzTableEditing());
      await b.tap(1, 'a');
      await b.key(_edit);
      await b.key(_tab);
      await b.key(_escape);
      await expectAlone('b1');
      await b.key(_edit);
      await b.key(_tab, shift: true);
      await b.key(_escape);
      await expectAlone('a1');
    });

    testWidgets('Tab goes over columns that take no typing', (tester) async {
      b = SelectionBench(tester)..readOnly = {'b'};
      await b.pump(editing: const MzTableEditing(tabToEditable: true));
      await b.tap(1, 'a');
      await b.key(_edit);
      await b.key(_tab);
      await b.key(_escape);
      await expectAlone('c1');
    });

    testWidgets('Tab wraps to the next row, Shift+Tab back', (tester) async {
      b = SelectionBench(tester);
      await b.pump(editing: const MzTableEditing());
      await b.tap(1, 'c');
      await b.key(_edit);
      await b.key(_tab);
      await b.key(_escape);
      await expectAlone('a2');
      await b.key(_edit);
      await b.key(_tab, shift: true);
      await b.key(_escape);
      await expectAlone('c1');
    });

    for (final (move, cell) in [
      (MzEnterMove.stay, 'a1'),
      (MzEnterMove.down, 'a2'),
      (MzEnterMove.nextEditable, 'c1'),
    ]) {
      testWidgets('Enter takes the cell it goes to: ${move.name}', (
        tester,
      ) async {
        b = SelectionBench(tester)..readOnly = {'b'};
        await b.pump(editing: MzTableEditing(enterMove: move));
        await b.tap(1, 'a');
        await b.key(_edit);
        await type(tester, 'new');
        await enter(tester);
        await expectAlone(cell);
      });
    }

    testWidgets('a value typed over the cell goes on with an arrow', (
      tester,
    ) async {
      b = SelectionBench(tester);
      await b.pump(editing: const MzTableEditing());
      await b.tap(1, 'a');
      await b.key(LogicalKeyboardKey.keyQ);
      await b.key(_down);
      await expectAlone('a2');
    });

    testWidgets('a refused value holds the cursor and the selection until it '
        'is taken', (tester) async {
      b = SelectionBench(tester);
      await b.pump(
        editing: MzTableEditing(
          enterMove: MzEnterMove.down,
          validate: (_, _, value) => value == 'bad' ? 'no' : null,
        ),
      );
      await b.tap(1, 'a');
      await b.key(_edit);
      await type(tester, 'bad');
      for (final leave in [() => enter(tester), () => b.key(_tab)]) {
        await leave();
        expect(cursor(), 'a1');
        expect(b.shown, {'a1'});
      }
      await type(tester, 'good');
      await enter(tester);
      await expectAlone('a2');
    });

    testWidgets('Escape goes nowhere, also with a refused value', (
      tester,
    ) async {
      b = SelectionBench(tester);
      await b.pump(editing: MzTableEditing(validate: (_, _, _) => 'no'));
      await b.tap(1, 'a');
      await b.key(_edit);
      await type(tester, 'bad');
      await b.key(_tab);
      await b.key(_escape);
      await expectAlone('a1');
    });

    testWidgets('the report comes once for each move, after the one of the '
        'cursor', (tester) async {
      b = SelectionBench(tester);
      final told = <String>[];
      await b.pump(
        editing: const MzTableEditing(),
        navigation: MzTableNavigation.cells(
          onCursorChanged: (change) =>
              told.add('cursor ${change.column}${change.rowKey}'),
        ),
        selection: () => MzTableSelection.cells(
          onRangeChanged: (change) => told.add('range ${change.ranges.single}'),
        ),
      );
      await b.tap(0, 'a');
      await b.key(_down);
      told.clear();
      await b.key(_edit);
      expect(told, isEmpty);
      await b.key(_tab);
      expect(told, ['cursor b1', 'range ${const MzCellRange.cell(1, 'b')}']);
    });
  });

  group('an edit in a range', () {
    testWidgets('that starts and is given up leaves it', (tester) async {
      b = SelectionBench(tester);
      await b.pump(editing: const MzTableEditing());
      await b.tap(1, 'a');
      await b.key(_down, shift: true);
      await b.key(_edit);
      expect(b.shown, {'a1', 'a2'});
      await b.key(_escape);
      expect(b.shown, {'a1', 'a2'});
      expect(await b.delete(), {'a1', 'a2'});
    });

    testWidgets('that Tab goes on from takes the next cell alone', (
      tester,
    ) async {
      b = SelectionBench(tester);
      await b.pump(editing: const MzTableEditing());
      await b.tap(1, 'b');
      await b.key(_down, shift: true);
      await b.key(_edit);
      await b.key(_tab);
      await b.key(_escape);
      await expectAlone('c2');
    });

    testWidgets('and one that starts beside it takes its cell', (tester) async {
      b = SelectionBench(tester);
      await b.pump(editing: const MzTableEditing());
      await b.tap(1, 'a');
      await b.key(_down, shift: true);
      await b.tap(4, 'c', ctrl: true);
      await b.tap(4, 'c', ctrl: true);
      expect(cursor(), 'c4');
      expect(b.shown, {'a1', 'a2'});
      await b.key(_edit);
      expect(b.shown, {'c4'});
      await b.key(_escape);
      await expectAlone('c4');
    });
  });

  testWidgets('a row that goes while it is edited gives the commands no other '
      'one', (tester) async {
    b = SelectionBench(tester);
    await b.pump(editing: const MzTableEditing());
    await b.tap(1, 'a');
    await b.key(_edit);
    await b.key(_tab);
    b.rows = [0, 2, 3, 4, 5];
    await b.refresh();
    await tester.pump();
    expect(b.shown, isEmpty);
    expect(await b.delete(), isEmpty);
    expect(await b.paste('x'), isEmpty);
    await b.key(_down);
    await expectAlone('b3');
  });

  testWidgets('new data leaves the cursor on the header after the selected row '
      'went', (tester) async {
    b = SelectionBench(tester, rows: ['g0', 1, 2]);
    await b.pump();
    await b.tap(1, 'a');
    b.rows = ['g0'];
    await b.refresh();
    await b.key(_right, shift: true);
    await b.key(_escape);
    expect(b.range.ranges, const [MzCellRange.cell(-1, 'a')]);
    await b.key(LogicalKeyboardKey.arrowUp);
    expect(b.controller.cursor.value?.isHeader, isTrue);
    for (final row in [4, 5]) {
      b.rows = [...b.rows, row];
      await b.refresh();
      expect(tester.takeException(), isNull);
      expect(b.controller.cursor.value?.isHeader, isTrue);
    }
  });

  testWidgets('leaving the detail of a row takes the cell the cursor goes to', (
    tester,
  ) async {
    b = SelectionBench(tester);
    await b.pump(
      details: MzRowDetails(
        expanded: const {1},
        onExpansionChanged: (_) {},
        builder: (context, index) => const SizedBox(
          height: 40,
          child: Focus(debugLabel: 'detail', child: SizedBox.expand()),
        ),
      ),
    );
    await b.tap(1, 'a');
    await b.key(_right);
    await b.key(_right);
    await b.key(_tab);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'detail');
    await b.key(_tab);
    await expectAlone('a2');
  });

  testWidgets('Down from a filter box takes the cell under it', (tester) async {
    b = SelectionBench(tester);
    await b.pump(filtering: MzTableFiltering(onChanged: (_) {}));
    await b.tap(2, 'a');
    await tester.tap(find.byType(EditableText).at(1));
    await tester.pump();
    await b.key(_down);
    await expectAlone('b0');
  });

  testWidgets('the intent that edits a cell takes that cell', (tester) async {
    b = SelectionBench(tester);
    await b.pump(editing: const MzTableEditing());
    await b.tap(1, 'a');
    Actions.invoke(
      tester.element(find.byType(RawMzTableRow).last),
      const MzEditCellIntent(cell: MzTableVicinity(row: 3, column: 'c')),
    );
    await tester.pump();
    expect(b.shown, {'c3'});
    await b.key(_escape);
    await expectAlone('c3');
  });

  group('code that moves the cursor', () {
    testWidgets('to a cell beside the selection takes that cell, unreported', (
      tester,
    ) async {
      b = SelectionBench(tester);
      await b.pump();
      await b.tap(1, 'a');
      b.changes.clear();
      b.controller.cursor.focusCell(3, 'c', rowKey: 3);
      await tester.pump();
      expect(b.changes, isEmpty);
      await expectAlone('c3');
    });

    testWidgets('to a cell in the selection leaves it', (tester) async {
      b = SelectionBench(tester);
      await b.pump();
      await b.tap(1, 'a');
      await b.key(_down, shift: true);
      await b.key(_right, shift: true);
      b.controller.cursor.focusCell(1, 'b', rowKey: 1);
      await tester.pump();
      expect(b.shown, {'a1', 'b1', 'a2', 'b2'});
      expect(await b.delete(), {'a1', 'b1', 'a2', 'b2'});
    });

    testWidgets('to a row the next build brings takes the cell of that row', (
      tester,
    ) async {
      b = SelectionBench(tester);
      await b.pump();
      await b.tap(1, 'a');
      b.controller.cursor.focusCell(0, 'b', rowKey: 9);
      b.rows = [0, 1, 2, 9, 3];
      await b.refresh();
      await expectAlone('b9');
    });

    testWidgets('to a row of an order the table did not build yet', (
      tester,
    ) async {
      b = SelectionBench(tester);
      await b.pump();
      await b.tap(1, 'a');
      b.rows = [5, 4, 3, 2, 1, 0];
      b.controller.cursor.focusCell(1, 'a', rowKey: 4);
      await b.refresh();
      await expectAlone('a4');
    });

    testWidgets('leaves the selection for the header and for a column that '
        'takes none', (tester) async {
      b = SelectionBench(tester)..locked = {'c'};
      await b.pump();
      await b.tap(1, 'a');
      b.controller.cursor.focusCell(2, 'c', rowKey: 2);
      await tester.pump();
      expect(b.shown, {'a1'});
      b.controller.cursor.value = const MzCellPosition.header(column: 'b');
      await tester.pump();
      expect(b.shown, {'a1'});
    });

    testWidgets('selects nothing where nothing is selected', (tester) async {
      b = SelectionBench(tester)..ticked = const MzSelectedRows({2});
      await b.pump(selection: b.both);
      b.controller.cursor.focusCell(1, 'b', rowKey: 1);
      await tester.pump();
      expect(b.range.isEmpty, isTrue);
    });

    testWidgets('starts an edit there without a cell that takes the focus', (
      tester,
    ) async {
      b = SelectionBench(tester);
      await b.pump(
        navigation: const MzTableNavigation.cells(
          focusMode: MzCellFocusMode.none,
        ),
        editing: const MzTableEditing(trigger: MzEditTrigger.tap),
      );
      await b.tap(1, 'a');
      expect(cursor(), 'a1');
      await b.tap(3, 'c');
      expect(cursor(), 'c3');
      expect(b.shown, {'c3'});
    });
  });

  testWidgets('the focus that comes in by Tab selects nothing beside ticked '
      'rows', (tester) async {
    b = SelectionBench(tester)..ticked = const MzSelectedRows({2});
    await b.pump(selection: b.both);
    await b.key(_tab);
    expect(b.range.isEmpty, isTrue);
  });

  testWidgets('onCursorChanged sees the new range on arrow keys and keeps it '
      'if the callback throws', (tester) async {
    b = SelectionBench(tester);
    final seenRanges = <List<MzCellRange>>[];
    var shouldThrow = false;
    await b.pump(
      navigation: MzTableNavigation.cells(
        onCursorChanged: (change) {
          seenRanges.add(b.range.ranges);
          if (shouldThrow) throw StateError('boom');
        },
      ),
    );
    await b.tap(1, 'a');
    seenRanges.clear();
    await b.key(_right);
    expect(seenRanges, [
      [const MzCellRange.cell(1, 'b')],
    ]);
    shouldThrow = true;
    await b.key(_right);
    expect(tester.takeException(), isStateError);
    expect(cursor(), 'c1');
    expect(b.shown, {'c1'});
  });

  group('commands ignore stale selection when cursor is off data cells '
      '(N-379)', () {
    Future<void> expectNoCommand() async {
      expect(await b.delete(), isEmpty);
      expect(await b.cut(), isEmpty);
      expect(await b.copy(), isNull);
      expect(await b.paste('x'), isEmpty);
    }

    testWidgets('unselectable editable column after Tab from editor', (
      tester,
    ) async {
      b = SelectionBench(tester)..locked = {'b'};
      await b.pump(editing: const MzTableEditing());
      await b.tap(1, 'a');
      await b.key(_edit);
      await b.key(_tab);
      await b.key(_escape);
      expect(cursor(), 'b1');
      await expectNoCommand();
    });

    testWidgets('group row in cell focus and row focus', (tester) async {
      b = SelectionBench(tester, rows: [0, 1, 'g0', 2, 3]);
      await b.pump();
      await b.tap(1, 'a');
      await b.key(_down);
      expect(cursor(), 'ag0');
      await expectNoCommand();

      b = SelectionBench(tester, rows: [0, 1, 'g0', 2, 3]);
      await b.pump(rowFocus: true, selection: b.rowsAlone);
      await b.tap(1, 'a');
      await b.key(_down);
      expect(b.controller.cursor.value?.rowKey, 'g0');
      await expectNoCommand();
    });

    testWidgets('header row after ArrowUp from first row', (tester) async {
      b = SelectionBench(tester);
      await b.pump();
      await b.tap(0, 'a');
      await b.key(LogicalKeyboardKey.arrowUp);
      expect(b.controller.cursor.value?.isHeader, isTrue);
      await expectNoCommand();
    });

    testWidgets('checkbox column in cell focus, also with ticked rows', (
      tester,
    ) async {
      b = SelectionBench(tester)..ticked = const MzSelectedRows({2});
      await b.pump(selection: b.both);
      await b.tap(1, 'a');
      await b.key(LogicalKeyboardKey.arrowLeft);
      expect(b.controller.cursor.value?.column, 'select');
      await expectNoCommand();
    });

    testWidgets('row focus with checkbox column still acts on data row', (
      tester,
    ) async {
      b = SelectionBench(tester);
      await b.pump(rowFocus: true, selection: b.rowsAlone);
      await b.tap(1, 'a');
      expect(await b.delete(), {'a1', 'b1', 'c1'});
    });

    testWidgets('column header click after checkbox clears off-cell cursor', (
      tester,
    ) async {
      b = SelectionBench(tester);
      await b.pump(selection: b.both);
      await b.tap(1, 'select');
      expect(b.controller.cursor.value?.column, 'select');
      await b.tapHeader('b');
      expect(await b.copy(), 'b0\nb1\nb2\nb3\nb4\nb5');
      expect(await b.delete(), {'b0', 'b1', 'b2', 'b3', 'b4', 'b5'});
    });
  });
}
