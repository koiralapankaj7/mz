// The keys over rows the focus may not enter: each key goes to the next cell
// it may, however far, from what the app says at that press; and it asks for
// no row that a run of rows (`MzTableNavigation.nextFocusableRow`,
// `MzTableDelegate.rowRuns`) passes over.

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/fuzz_seeds.dart';
import '../support/keys_table.dart';

const _ids = ['a', 'b', 'c'];

/// A table whose open cells the test changes between keys, and what each key
/// asked of the app.
class _Table {
  _Table(this.tester, this.rows);

  final WidgetTester tester;
  final int rows;
  final node = FocusNode();
  final c = MzTableController();

  bool Function(int row, int column) open = (_, _) => true;
  int? Function(int row, {required bool forward})? nextRow;
  int asked = 0;

  /// The keys that went past the end, and how often the table asked for what is
  /// after its rows.
  final pastEnd = <MzCursorPastEnd>[];
  int after = 0;

  Future<void> pump() => pumpKeys(
    tester,
    MzTable.builder(
      controller: c,
      focusNode: node,
      rowCount: rows,
      rowKey: (row) => row,
      indexOfRowKey: (key) => key as int,
      itemExtent: 30,
      columns: keyColumns(_ids),
      navigation: MzTableNavigation.cells(
        header: false,
        canActivate: (cell) {
          asked++;
          return open(cell.row, _ids.indexOf(cell.column as String));
        },
        nextFocusableRow: nextRow,
        onCursorPastEnd: pastEnd.add,
        focusAfterRows: () {
          after++;
          return false;
        },
      ),
    ),
  );

  Future<void> start(int row, int column) async {
    addTearDown(node.dispose);
    addTearDown(c.dispose);
    await pump();
    c.cursor.focusCell(row, _ids[column]);
    node.requestFocus();
    await tester.pump();
  }

  (int, int) get at =>
      (c.cursor.value!.row, _ids.indexOf(c.cursor.value!.column! as String));

  /// The calls the app got while [press] ran.
  Future<int> cost(Future<void> Function() press) async {
    asked = 0;
    await press();
    return asked;
  }
}

/// Where [press] goes from [at] in [rows] rows whose [open] cells take the
/// focus: a plain search in the key's order.
(int, int) _expected(
  _Press press,
  (int, int) at,
  int rows,
  bool Function(int row, int column) open,
) {
  final (row, column) = at;
  final inOrder = [
    for (var r = 0; r < rows; r++)
      for (var c = 0; c < _ids.length; c++) (r, c),
  ];
  final place = row * _ids.length + column;
  final path = switch (press) {
    _Press.down => [for (var r = row + 1; r < rows; r++) (r, column)],
    _Press.up => [for (var r = row - 1; r >= 0; r--) (r, column)],
    _Press.right => [for (var c = column + 1; c < _ids.length; c++) (row, c)],
    _Press.left => [for (var c = column - 1; c >= 0; c--) (row, c)],
    _Press.tab => inOrder.sublist(place + 1),
    _Press.shiftTab => inOrder.sublist(0, place).reversed,
    _Press.tableEnd => inOrder.reversed,
    _Press.tableStart => inOrder,
  };
  return path.where((cell) => open(cell.$1, cell.$2)).firstOrNull ?? at;
}

enum _Press {
  down,
  up,
  right,
  left,
  tab,
  shiftTab,
  tableEnd,
  tableStart;

  Future<void> send(WidgetTester tester) => switch (this) {
    down => key(tester, LogicalKeyboardKey.arrowDown),
    up => key(tester, LogicalKeyboardKey.arrowUp),
    right => key(tester, LogicalKeyboardKey.arrowRight),
    left => key(tester, LogicalKeyboardKey.arrowLeft),
    tab => key(tester, LogicalKeyboardKey.tab),
    shiftTab => chord(
      tester,
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.tab,
    ),
    tableEnd => chord(
      tester,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.end,
    ),
    tableStart => chord(
      tester,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.home,
    ),
  };
}

/// The rows of a run of one kind between two data rows, as runs, and how often
/// the table asked for one row's kind.
class _RunsDelegate extends MzTableDelegate {
  _RunsDelegate(int between, MzTableRowKind kind)
    : rowRuns = MzTableRowRuns.build(
        (add) => add
          ..call(1)
          ..call(between, kind: kind)
          ..call(1),
      );

  int kindReads = 0;

  @override
  final MzTableRowRuns rowRuns;

  @override
  int get rowCount => rowRuns.rowCount;

  @override
  MzTableRowKind rowKindAt(int index) {
    kindReads++;
    return super.rowKindAt(index);
  }
}

void main() {
  for (final seed in fuzzSeeds(20)) {
    testWidgets('random keys and open cells against a plain search, seed '
        '$seed', (tester) async {
      final random = Random(seed);
      const rows = 25;
      final closed = <(int, int)>{};
      final t = _Table(tester, rows)
        ..open = (row, column) => !closed.contains((row, column));
      // Half the seeds tell where the open rows are.
      if (seed.isEven) {
        t.nextRow = (row, {required forward}) {
          for (var r = row; r >= 0 && r < rows; r += forward ? 1 : -1) {
            for (var c = 0; c < _ids.length; c++) {
              if (t.open(r, c)) return r;
            }
          }
          return null;
        };
      }
      await t.start(random.nextInt(rows), random.nextInt(_ids.length));
      var press = _Press.down;
      for (var step = 0; step < 100; step++) {
        if (random.nextInt(3) == 0) {
          // The app closes or opens rows (mostly) or cells, up to the
          // table's end or not, never the one the cursor is on.
          final first = random.nextInt(rows);
          final last = random.nextBool()
              ? rows
              : min(rows, first + random.nextInt(rows));
          final only = random.nextInt(4) == 0 ? random.nextInt(3) : null;
          final closes = random.nextBool();
          for (var r = first; r < last; r++) {
            for (var c = 0; c < _ids.length; c++) {
              if (only != null && c != only) continue;
              closes ? closed.add((r, c)) : closed.remove((r, c));
            }
          }
          closed.remove(t.at);
          await t.pump();
        }
        // Often the same key again, as one is pressed until it moves.
        if (random.nextBool()) {
          press = _Press.values[random.nextInt(_Press.values.length)];
        }
        final from = t.at;
        final to = _expected(press, from, rows, t.open);
        await press.send(tester);
        expect(t.at, to, reason: 'step $step: ${press.name} from $from');
        t.node.requestFocus();
        await tester.pump();
      }
    });
  }

  group('a run of 50,000 rows the app closed', () {
    const rows = 50000;
    late _Table t;

    Future<void> pump(WidgetTester tester, {int? then, int at = 0}) {
      t = _Table(tester, rows)..open = (row, _) => row <= 5 || row == then;
      return t.start(at, 1);
    }

    testWidgets('is crossed', (tester) async {
      await pump(tester, then: rows - 2, at: 5);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(t.at, (rows - 2, 1));
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(t.at, (5, 1));
    });

    testWidgets('at the end is passed by Ctrl+End', (tester) async {
      await pump(tester);
      await _Press.tableEnd.send(tester);
      expect(t.at, (5, 2));
    });

    testWidgets('asks the app once a row, and not at all in a run it tells', (
      tester,
    ) async {
      await pump(tester, at: 5);
      Future<int> down() =>
          t.cost(() => key(tester, LogicalKeyboardKey.arrowDown));
      expect(await down(), inInclusiveRange(rows - 6, rows));
      expect(t.at, (5, 1));

      t.nextRow = (row, {required forward}) =>
          row <= 5 ? row : (forward ? null : 5);
      await t.pump();
      expect(await down(), lessThan(10));
      expect(await t.cost(() => _Press.tableEnd.send(tester)), lessThan(10));
      expect(t.at, (5, 2));
      expect(await t.cost(() => _Press.tab.send(tester)), lessThan(10));
    });
  });

  for (final told in [false, true]) {
    testWidgets('a key goes past the end from the last row only, not from the '
        'last open one (rows told: $told)', (tester) async {
      var last = 4;
      final t = _Table(tester, 20)..open = (row, _) => row <= last;
      if (told) {
        t.nextRow = (row, {required forward}) =>
            row <= last ? row : (forward ? null : last);
      }
      await t.start(last, 1);
      for (final press in [_Press.down, _Press.tableEnd]) {
        await press.send(tester);
        expect(t.at.$1, last);
      }
      expect(t.pastEnd, isEmpty);
      expect(t.after, 0);
      last = 19;
      await _Press.tableEnd.send(tester);
      expect(t.at.$1, last);
      await _Press.down.send(tester);
      expect(t.pastEnd, hasLength(1));
      expect(t.after, 1);
    });
  }

  for (final kind in [MzTableRowKind.placeholder, MzTableRowKind.custom]) {
    testWidgets('a run of 50,000 rows of $kind is passed unread', (
      tester,
    ) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      final node = FocusNode();
      addTearDown(node.dispose);
      final delegate = _RunsDelegate(50000, kind);
      await pumpKeys(
        tester,
        MzTable(
          delegate: delegate,
          controller: c,
          focusNode: node,
          itemExtent: 30,
          columns: keyColumns(_ids),
          navigation: const MzTableNavigation.cells(),
        ),
      );
      c.cursor.focusCell(0, 'a');
      node.requestFocus();
      await tester.pump();
      delegate.kindReads = 0;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      expect(c.cursor.value?.row, 50001);
      expect(delegate.kindReads, lessThan(100));
      await tester.pump();
    });
  }
}
