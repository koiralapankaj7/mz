// Which pinned rows stay over each row, against a plain model of the docs of
// [MzRowPin].
//
// ignore_for_file: invalid_use_of_internal_member

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart' show MzRowSlotKinds;

import '../support/fuzz_seeds.dart';
import '../support/grouped_rows.dart';

MzTableGroup _group(String key, {int depth = 0}) => MzTableGroup(
  key: key,
  columnId: 'name',
  value: key,
  depth: depth,
  count: 1,
  collapsed: false,
);

/// Rows that each tell the group they are in.
class _Rows extends GroupedRows {
  _Rows(super.entries, this.groups);

  final List<int?> groups;

  @override
  int? groupRowOf(int index) => groups[index];
}

/// A table's rows with their pins. Those before [first] pin with the header.
class _Table {
  _Table(
    List<Object?> entries,
    List<int?> groups,
    this.pins, {
    this.first = 0,
    MzTableGrouping grouping = const MzTableGrouping(),
  }) : rows = _Rows(entries, groups) {
    final kinds = MzRowSlotKinds(rows, first, grouping, (i) => pins[i]);
    _index = MzSliverItemRuns.build((add) {
      add(1, kind: const MzSliverItemKind.header(level: 0));
      for (var i = first; i < entries.length; i++) {
        add(1, kind: kinds.of(i));
      }
    }).index;
  }

  final _Rows rows;
  final Map<int, MzRowPin> pins;
  final int first;
  late final MzSliverIndex _index;

  /// The rows that stay over row [i], the topmost first.
  List<int> over(int i) {
    final over = <int>[];
    var slot = _index.pinParentAt(i - first + 1);
    while (slot > 0) {
      over.insert(0, slot - 1 + first);
      slot = _index.pinParentAt(slot);
    }
    return over;
  }

  bool _isGroup(int i) => rows.rowKindAt(i).isGroup;
  int _level(int i) => pins[i]?.level ?? 0;
  bool _leads(int i) => pins[i]?.isLeading ?? _isGroup(i);

  /// The same by the docs: a row holds to the end of its group, unless a later
  /// one of that group at its level or a lower one takes its place. The row of
  /// a nested group is one of these.
  List<int> expectedOver(int i) {
    final path = [i];
    for (var g = rows.groups[i]; g != null; g = rows.groups[g]) {
      path.insert(0, g);
    }
    final over = <int>[];
    int? group;
    for (final next in path) {
      final held = <int>[];
      for (var k = max(group ?? 0, first); k < next; k++) {
        if (rows.groups[k] != group || k == group || !_leads(k)) continue;
        held
          ..removeWhere((row) => _level(row) >= _level(k))
          ..add(k);
      }
      held.removeWhere(
        (row) => _isGroup(row) || _leads(next) && _level(row) >= _level(next),
      );
      over.addAll(held);
      if (next != i && next >= first && _leads(next)) over.add(next);
      group = next;
    }
    return over;
  }
}

/// The levels at which the group rows of a table pin.
enum _Levels { one, byDepth, any, none }

/// The table of [random], whose group rows pin at [levels].
_Table _randomTable(
  Random random, {
  required _Levels levels,
  required bool top,
}) {
  final entries = <Object?>[];
  final groups = <int?>[];
  final pins = <int, MzRowPin>{};
  final levelOf = List.generate(3, (_) => random.nextInt(3));
  void add(Object? entry, int? group, [MzRowPin? pin]) {
    if (pin != null) pins[entries.length] = pin;
    entries.add(entry);
    groups.add(group);
  }

  void rowsOf(int? group, int depth) {
    for (var k = 1 + random.nextInt(5); k > 0; k--) {
      if (depth < 3 && random.nextInt(3) == 0) {
        final start = entries.length;
        add(_group('$start', depth: depth), group, switch (levels) {
          .one => null,
          .byDepth => MzRowPin.leading(level: levelOf[depth]),
          .any => MzRowPin.leading(level: random.nextInt(3)),
          .none => switch (random.nextInt(4)) {
            0 => MzRowPin.none,
            final level => MzRowPin.leading(level: level - 1),
          },
        });
        rowsOf(start, depth + 1);
        if (random.nextInt(4) == 0) add(GroupEnd(depth), start);
      } else {
        add('', group, switch (random.nextInt(5)) {
          0 => MzRowPin.trailing(level: random.nextInt(3)),
          1 || 2 => MzRowPin.leading(level: random.nextInt(3)),
          _ => null,
        });
      }
    }
  }

  rowsOf(null, 0);
  rowsOf(null, 0);
  return _Table(
    entries,
    groups,
    pins,
    first: top ? random.nextInt(min(4, entries.length)) : 0,
  );
}

void main() {
  group('after a nested group that stacks under a pinned row, that row stays '
      'over', () {
    test('a row that stacks under it, too', () {
      final table = _Table(
        [_group('A'), 'total', 'a', _group('B', depth: 1), 'b', 'units', 'a'],
        [null, 0, 0, 0, 3, 0, 0],
        const {
          1: MzRowPin.leading(),
          3: MzRowPin.leading(level: 1),
          5: MzRowPin.leading(level: 1),
        },
      );
      expect(table.over(4), [0, 1, 3]);
      expect(table.over(5), [0, 1]);
      expect(table.over(6), [0, 1, 5]);
    });

    test('a row that does not pin', () {
      final table = _Table(
        [_group('A'), 'total', _group('B', depth: 1), 'b', 'a'],
        [null, 0, 0, 2, 0],
        const {1: MzRowPin.leading(), 2: MzRowPin.leading(level: 1)},
      );
      expect(table.over(4), [0, 1]);
    });

    test('what comes after a row that pins at the bottom', () {
      final table = _Table(
        [_group('A'), 'total', _group('B', depth: 1), 'b', 'sum', 'a'],
        [null, 0, 0, 2, 0, 0],
        const {
          1: MzRowPin.leading(),
          2: MzRowPin.leading(level: 1),
          4: MzRowPin.trailing(level: 1),
        },
      );
      expect(table.over(5), [0, 1]);
    });
  });

  test('a group that ended is not over the rows after a later one that pins '
      'deeper', () {
    final table = _Table(
      [_group('A'), 'a', _group('B'), 'b', 'after'],
      [null, 0, null, 2, null],
      const {0: MzRowPin.leading(), 2: MzRowPin.leading(level: 1)},
    );
    expect(table.over(3), [2]);
    expect(table.over(4), isEmpty);
  });

  for (final (name, grouping, pin) in const [
    ('MzRowPin.none', MzTableGrouping(), MzRowPin.none),
    ('its grouping', MzTableGrouping(pinned: false), null),
  ]) {
    test('a pinned row stays over a nested group that does not pin by $name, '
        'and over the rows after it', () {
      final table = _Table(
        [_group('A'), 'total', _group('B', depth: 1), 'b', 'a'],
        [null, 0, 0, 2, 0],
        {0: MzRowPin.none, 1: const MzRowPin.leading(level: 2), 2: ?pin},
        grouping: grouping,
      );
      expect(
        [for (var i = 2; i < 5; i++) table.over(i)],
        [
          [1],
          [1],
          [1],
        ],
      );
    });
  }

  for (final (name, levels, top) in const [
    ('groups that pin at one level', _Levels.one, false),
    ('groups that pin at a level by their depth', _Levels.byDepth, false),
    ('groups that pin at any level', _Levels.any, false),
    ('groups among the rows that pin with the header', _Levels.one, true),
    ('groups at any level, also among those rows', _Levels.any, true),
    ('groups at any level or none', _Levels.none, false),
    ('groups at any level or none, also among those rows', _Levels.none, true),
  ]) {
    test('random rows with $name', () {
      for (final seed in fuzzSeeds(1000)) {
        final table = _randomTable(Random(seed), levels: levels, top: top);
        for (var i = table.first; i < table.rows.groups.length; i++) {
          // What pins at the bottom, or ends its group, has nothing over it.
          if (table.rows.rowKindAt(i).isGroupFooter) continue;
          if (table.pins[i]?.isTrailing ?? false) continue;
          expect(
            table.over(i),
            table.expectedOver(i),
            reason:
                'seed $seed, row $i of ${table.rows.groups} with '
                '${table.pins}, from ${table.first}',
          );
        }
      }
    });
  }
}
