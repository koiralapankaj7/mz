// The pointer screen state holds (table/mz_screen_pointer.dart, contract
// A7): the one rule that finds its row again, by key or by index, and of
// its own kind only.

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';

void main() {
  group('MzScreenPointer.rowIn', () {
    test('by the key index', () {
      final rows = MzTableBuilderDelegate(
        rowCount: 10,
        rowKey: (i) => 'k$i',
        indexOfRowKey: (k) => int.parse((k as String).substring(1)),
      );
      expect(
        MzScreenPointer.cursor(const MzCellPosition(row: 0, rowKey: 'k7'))
            .rowIn(rows),
        7,
      );
      expect(
        MzScreenPointer.cursor(const MzCellPosition(row: 0, rowKey: 'k70'))
            .rowIn(rows),
        isNull,
      );
    });

    test('without a key index: at its place, else searched outward', () {
      final rows = MzTableBuilderDelegate(rowCount: 10, rowKey: (i) => 'k$i');
      expect(
        MzScreenPointer.cursor(const MzCellPosition(row: 4, rowKey: 'k4'))
            .rowIn(rows),
        4,
      );
      expect(
        MzScreenPointer.cursor(const MzCellPosition(row: 4, rowKey: 'k6'))
            .rowIn(rows),
        6,
      );
      expect(
        MzScreenPointer.cursor(const MzCellPosition(row: 4, rowKey: 'gone'))
            .rowIn(rows),
        isNull,
      );
    });

    test('a pointer finds only a row of its own kind', () {
      // Unkeyed: the index is the identity; a group row that takes the
      // place of a data row (or the other way round) is not its row.
      var groups = {1};
      final rows = MzTableBuilderDelegate(
        rowCount: 4,
        rowKindAt: (i) => groups.contains(i)
            ? const MzTableRowKind.group(level: 0)
            : MzTableRowKind.row,
      );
      final data = MzScreenPointer.at(rows, 2);
      final group = MzScreenPointer.at(rows, 1);
      expect(data.rowIn(rows), 2);
      expect(group.rowIn(rows), 1);
      groups = {2};
      expect(data.rowIn(rows), isNull, reason: 'a data pointer on a group');
      expect(group.rowIn(rows), isNull, reason: 'a group pointer on data');
      // Keyed: found by key, and of its kind there.
      final keyed = MzTableBuilderDelegate(
        rowCount: 4,
        rowKey: (i) => 'k$i',
        rowKindAt: (i) => groups.contains(i)
            ? const MzTableRowKind.group(level: 0)
            : MzTableRowKind.row,
      );
      groups = {};
      final k2 = MzScreenPointer.at(keyed, 2);
      groups = {2};
      expect(k2.rowIn(keyed), isNull);
      // The cursor rests on any row: it has no kind.
      expect(
        MzScreenPointer.cursor(const MzCellPosition(row: 2)).rowIn(rows),
        2,
      );
    });

    test('equal pointers point at the same row: a keyed one by its key', () {
      const a = MzScreenPointer(row: 1, rowKey: 'k', kind: MzTableRowKind.row);
      const moved = MzScreenPointer(
        row: 7,
        rowKey: 'k',
        kind: MzTableRowKind.row,
      );
      expect(a, moved);
      expect(a.hashCode, moved.hashCode);
      expect(
        const MzScreenPointer(row: 1, kind: MzTableRowKind.row),
        isNot(const MzScreenPointer(row: 2, kind: MzTableRowKind.row)),
      );
    });

    test('unkeyed: its index while the rows reach it', () {
      const rows = MzTableBuilderDelegate(rowCount: 3);
      expect(
        MzScreenPointer.cursor(const MzCellPosition(row: 2)).rowIn(rows),
        2,
      );
      expect(
        MzScreenPointer.cursor(const MzCellPosition(row: 3)).rowIn(rows),
        isNull,
      );
    });

    test(
      'rowIn handles 0-row delegate and huge at without O(at) scan (#100)',
      () {
        const empty = MzTableBuilderDelegate(rowCount: 0);
        expect(
          const MzScreenPointer(
            row: 1000000,
            rowKey: 'k',
            kind: MzTableRowKind.row,
          ).rowIn(empty),
          isNull,
        );
        var reads = 0;
        final small = MzTableBuilderDelegate(
          rowCount: 5,
          rowKey: (i) {
            reads++;
            return 'k$i';
          },
        );
        expect(
          const MzScreenPointer(
            row: 1000000,
            rowKey: 'k2',
            kind: MzTableRowKind.row,
          ).rowIn(small),
          2,
        );
        expect(reads, lessThanOrEqualTo(5));
      },
    );
  });
}
