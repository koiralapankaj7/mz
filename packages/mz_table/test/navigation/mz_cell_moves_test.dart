// The cursor moves as pure functions (navigation/mz_cell_moves.dart),
// ported from the legacy table's move: arrows, page keys, Home / End,
// Ctrl+arrows to the data edge, Tab across rows and past the end.

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/navigation/mz_cell_moves.dart';

MzCellGrid _grid({
  int rows = 10,
  int columns = 4,
  Set<int> off = const {},
  bool rtl = false,
  bool rowMode = false,
}) => MzCellGrid(
  rowCount: rows,
  columnCount: columns,
  isRow: (i) => !off.contains(i),
  canFocus: (r, c) => true,
  pageRows: 3,
  rtl: rtl,
  rowMode: rowMode,
);

(int, int)? _to(MzCellGrid grid, int row, int column, MzTableMove move) =>
    switch (mzMoveCell(grid, row, column, move)) {
      null => null,
      final m => (m.row, m.column),
    };

void main() {
  test('the arrows move one cell and stop at the edges', () {
    final grid = _grid();
    expect(_to(grid, 1, 1, MzTableMove.down), (2, 1));
    expect(_to(grid, 1, 1, MzTableMove.up), (0, 1));
    expect(_to(grid, 1, 1, MzTableMove.right), (1, 2));
    expect(_to(grid, 1, 1, MzTableMove.left), (1, 0));
    expect(_to(grid, 0, 0, MzTableMove.up), (0, 0));
    expect(_to(grid, 0, 3, MzTableMove.right), (0, 3));
  });

  test('right-to-left mirrors left and right', () {
    final grid = _grid(rtl: true);
    expect(_to(grid, 1, 1, MzTableMove.right), (1, 0));
    expect(_to(grid, 1, 1, MzTableMove.left), (1, 2));
  });

  test('rows the focus cannot take are passed', () {
    final grid = _grid(off: {2, 3});
    expect(_to(grid, 1, 0, MzTableMove.down), (4, 0));
    expect(_to(grid, 4, 0, MzTableMove.up), (1, 0));
  });

  test('page keys move by a page; the edges go to the data edge', () {
    final grid = _grid();
    expect(_to(grid, 1, 1, MzTableMove.pageDown), (4, 1));
    expect(_to(grid, 4, 1, MzTableMove.pageUp), (1, 1));
    expect(_to(grid, 4, 1, MzTableMove.lastRow), (9, 1));
    expect(_to(grid, 4, 1, MzTableMove.firstRow), (0, 1));
    expect(_to(grid, 4, 1, MzTableMove.rowEnd), (4, 3));
    expect(_to(grid, 4, 1, MzTableMove.rowStart), (4, 0));
    expect(_to(grid, 4, 1, MzTableMove.tableEnd), (9, 3));
    expect(_to(grid, 4, 1, MzTableMove.tableStart), (0, 0));
  });

  test('Tab wraps to the next row and lets the key go past the end', () {
    final grid = _grid(rows: 2);
    expect(_to(grid, 0, 3, MzTableMove.nextCell), (1, 0));
    expect(_to(grid, 1, 0, MzTableMove.previousCell), (0, 3));
    expect(mzMoveCell(grid, 1, 3, MzTableMove.nextCell), isNull);
    expect(mzMoveCell(grid, 0, 0, MzTableMove.previousCell), isNull);
  });

  test('a move down from the last row is past the end', () {
    final grid = _grid(rows: 3);
    expect(mzMoveCell(grid, 2, 0, MzTableMove.down)?.pastEnd, isTrue);
    expect(mzMoveCell(grid, 1, 0, MzTableMove.down)?.pastEnd, isFalse);
  });

  test('the first key enters at the nearest row from where it was', () {
    final grid = _grid(off: {0, 1});
    expect(mzEntryCell(grid, 0, 0), (2, 0));
    expect(mzEntryCell(grid, 50, 9), (9, 3));
    expect(mzEntryCell(_grid(columns: 0), 0, 0), isNull);
  });

  group('regressions & coverage', () {
    test('mzMoveCell handles empty grid, OOB indices, tree walk, and group '
        'moves', () {
      expect(mzMoveCell(_grid(rows: 0), 0, 0, MzTableMove.down), isNull);
      expect(mzMoveCell(_grid(columns: 0), 0, 0, MzTableMove.down), isNull);
      expect(mzMoveCell(_grid(rows: 3), -1, 0, MzTableMove.down), isNull);
      expect(mzMoveCell(_grid(rows: 3), 3, 0, MzTableMove.down), isNull);
      expect(
        mzMoveCell(_grid(rows: 3, columns: 2), 0, 2, MzTableMove.down),
        isNull,
      );

      // Tree walk in row mode: right to first child, left back to parent.
      final nodes = <int, MzTreeNode>{
        0: const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
        1: const MzTreeNode(depth: 1, hasChildren: false, expanded: false),
        2: const MzTreeNode(depth: 1, hasChildren: false, expanded: false),
      };
      final treeGrid = MzCellGrid(
        rowCount: 3,
        columnCount: 2,
        isRow: (_) => true,
        canFocus: (_, _) => true,
        pageRows: 2,
        rowMode: true,
        treeAt: (i) => nodes[i],
      );
      expect(_to(treeGrid, 0, 0, MzTableMove.right), (1, 0));
      expect(_to(treeGrid, 2, 0, MzTableMove.left), (0, 0));
      expect(_to(treeGrid, 0, 0, MzTableMove.left), (0, 0));

      // Group row navigation: firstRow / lastRow from a group row.
      final groupGrid = MzCellGrid(
        rowCount: 4,
        columnCount: 2,
        isRow: (i) => i != 0,
        isGroup: (i) => i == 0,
        canFocus: (_, _) => true,
        pageRows: 2,
      );
      expect(_to(groupGrid, 0, 0, MzTableMove.lastRow), (3, 0));
      expect(_to(groupGrid, 0, 0, MzTableMove.firstRow), (0, 0));

      // Grid with neither data rows nor group rows returns -1 for rowAt.
      final noneGrid = MzCellGrid(
        rowCount: 3,
        columnCount: 2,
        isRow: (_) => false,
        isGroup: (_) => false,
        canFocus: (_, _) => false,
        pageRows: 2,
      );
      expect(noneGrid.groupOrRow(0, 1), -1);
      expect(noneGrid.groupOrRow(2, -1), -1);
    });
  });
}
