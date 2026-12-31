// The runs of a table's rows: the kinds and groups they tell, against the same
// rows told one by one, and a table over them against one asked row by row.
@TestOn('vm')
library;

// ignore_for_file: invalid_use_of_internal_member, a test of internals

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_table/mz_table.dart';

import '../support/fuzz_seeds.dart';
import '../support/grouped_rows.dart' show groupStartsOf;
import '../support/row_runs.dart';
import '../support/table_harness.dart';

List<MzTableRowKind> _kinds(math.Random random, int count) => [
  for (var i = 0; i < count; i++)
    switch (random.nextInt(12)) {
      0 || 1 => MzTableRowKind.group(level: random.nextInt(3)),
      2 => MzTableRowKind.groupFooter(level: random.nextInt(3)),
      3 => MzTableRowKind.custom,
      4 => MzTableRowKind.placeholder,
      _ => MzTableRowKind.row,
    },
];

void main() {
  test('the kind and the group row of each row are those of the rows', () {
    for (final seed in fuzzSeeds(50)) {
      final random = math.Random(seed);
      final kinds = _kinds(random, random.nextInt(60));
      final starts = groupStartsOf(kinds.length, (i) => kinds[i]);
      final runs = rowRunsOf(kinds);
      expect(runs.rowCount, kinds.length);
      final visited = <MzTableRowKind>[];
      runs.forEach((start, count, kind, level) {
        final group = starts[start];
        expect(level, group < 0 ? 0 : kinds[group].level + 1);
        expect(start, visited.length);
        visited.addAll(List.filled(count, kind));
      });
      expect(visited, kinds, reason: 'seed $seed');
      for (final (i, kind) in kinds.indexed) {
        expect(runs.kindAt(i), kind, reason: 'seed $seed, row $i');
        expect(
          runs.groupRowOf(i) ?? -1,
          starts[i],
          reason: 'seed $seed, row $i of $kinds',
        );
      }
    }
  });

  test('rows told one by one are read once and make the same runs', () {
    for (final seed in fuzzSeeds(50)) {
      final random = math.Random(seed);
      final kinds = _kinds(random, random.nextInt(60));
      final starts = groupStartsOf(kinds.length, (i) => kinds[i]);
      final reads = <String, int>{'kinds': 0, 'groups': 0};
      final told = MzTableRowRuns.of(
        MzTableBuilderDelegate(
          rowCount: kinds.length,
          rowKindAt: (i) {
            reads['kinds'] = reads['kinds']! + 1;
            return kinds[i];
          },
          groupRowOf: (i) {
            reads['groups'] = reads['groups']! + 1;
            return starts[i] < 0 ? null : starts[i];
          },
        ),
      );
      var groups = 0;
      for (final (i, start) in starts.indexed) {
        if (start >= 0 && (i == 0 || starts[i - 1] != start)) groups++;
      }
      expect(reads['kinds'], lessThanOrEqualTo(kinds.length + groups));
      expect(reads['groups'], lessThanOrEqualTo(kinds.length));

      List<Object> runsOf(MzTableRowRuns runs) {
        final all = <Object>[];
        runs.forEach(
          (start, n, kind, level) => all.add((start, n, kind, level)),
        );
        return all;
      }

      final joined = MzTableRowRuns.build((add) {
        for (var i = 0; i < kinds.length; i++) {
          final level = starts[i] < 0 ? 0 : kinds[starts[i]].level + 1;
          add(1, kind: kinds[i], level: level);
        }
      });
      expect(runsOf(told), runsOf(joined), reason: 'seed $seed');
      for (final (i, kind) in kinds.indexed) {
        expect((told.kindAt(i), told.groupRowOf(i) ?? -1), (kind, starts[i]));
      }
    }
  });

  test('rows of one kind added one by one are one run', () {
    final runs = MzTableRowRuns.build((add) {
      for (var i = 0; i < 4; i++) {
        add(1);
      }
      add(1, kind: const MzTableRowKind.group(level: 0));
      for (var i = 0; i < 4; i++) {
        add(1);
      }
      add(2, level: 0);
    });
    final counts = <int>[];
    runs.forEach((_, count, _, _) => counts.add(count));
    expect(counts, [4, 1, 4, 2]);
  });

  test('rows after nested groups are in the group their level names', () {
    final runs = MzTableRowRuns.build((add) {
      add(1, kind: MzTableRowKind.custom);
      add(1, kind: const MzTableRowKind.group(level: 0));
      add(1, kind: const MzTableRowKind.group(level: 1));
      add(2);
      add(3, level: 1);
      add(0);
      add(2, level: 0);
    });
    expect(
      [for (var i = 0; i < runs.rowCount; i++) runs.groupRowOf(i)],
      [null, null, 1, 2, 2, 1, 1, 1, null, null],
    );
  });

  test('a delegate tells kinds and groups by its runs', () {
    final runs = rowRunsOf(const [
      MzTableRowKind.group(level: 0),
      MzTableRowKind.row,
    ]);
    final delegate = MzTableBuilderDelegate(rowCount: 2, rowRuns: runs);
    expect(delegate.rowRuns, same(runs));
    expect(delegate.rowKindAt(0).isGroup, isTrue);
    expect(delegate.rowKindAt(1).isRow, isTrue);
    expect(delegate.groupRowOf(1), 0);
    expect(() => delegate.rowKindAt(2), throwsRangeError);
    expect(
      () => MzTableBuilderDelegate(
        rowCount: 2,
        rowRuns: runs,
        rowKindAt: (_) => MzTableRowKind.row,
      ),
      throwsAssertionError,
    );
    expect(
      () => MzTableRowRuns.build(
        (add) => add(2, kind: const MzTableRowKind.group(level: 0)),
      ),
      throwsAssertionError,
    );
  });

  testWidgets('a table over runs lays out as one asked row by row', (
    tester,
  ) async {
    for (final seed in fuzzSeeds(12)) {
      final random = math.Random(seed);
      final kinds = [
        const MzTableRowKind.group(level: 0),
        ..._kinds(random, 400).where((kind) => !kind.isGroupFooter),
      ];
      final levels = [
        for (final kind in kinds)
          if (!kind.isGroup && random.nextInt(8) == 0)
            random.nextInt(4)
          else
            null,
      ];
      final told = rowRunsOf(kinds, levels);
      final open = {for (var i = 0; i < 5; i++) random.nextInt(kinds.length)};
      final pinned = random.nextBool();
      final lead = random.nextInt(3);
      final trail = random.nextInt(3);
      final at = random.nextDouble();

      Future<Object> layOut({required bool runs}) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(const SizedBox());
        await pumpTable(
          tester,
          MzTable(
            delegate: MzTableBuilderDelegate(
              rowCount: kinds.length,
              rowKey: (i) => i,
              indexOfRowKey: (key) => key as int,
              rowRuns: runs ? told : null,
              rowKindAt: runs ? null : (i) => kinds[i],
              groupRowOf: runs ? null : told.groupRowOf,
              specialRowBuilder: (_, i, _) => SizedBox(
                height: kinds[i].isGroup && pinned ? 20.0 + i % 9 : 30,
              ),
            ),
            itemExtent: 30,
            columns: [MzColumn(id: 'a', title: 'A', text: (i) => '$i')],
            grouping: MzTableGrouping(pinned: pinned),
            pinning: MzTablePinning(
              leadingRowCount: lead,
              trailingRowCount: trail,
            ),
            rowDetails: MzRowDetails(
              expanded: open,
              builder: (_, _) => const SizedBox(height: 50),
            ),
            verticalDetails: ScrollableDetails.vertical(controller: controller),
          ),
        );
        controller.jumpTo(controller.position.maxScrollExtent * at);
        await tester.pump();
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        return [
          controller.position.maxScrollExtent,
          for (var i = 0; i < render.compiledIndex.itemCount; i++)
            (render.compiledIndex.kindAt(i), render.items.offsetAt(i)),
          for (final MapEntry(key: slot, value: box)
              in render.itemChildren.entries)
            if (box.hasSize) (slot, box.localToGlobal(Offset.zero), box.size),
        ].join('; ');
      }

      expect(
        await layOut(runs: true),
        await layOut(runs: false),
        reason: 'seed $seed',
      );
    }
  });

  // A group nested in another, then more rows of the outer one, then rows of
  // none.
  final returning = MzTableRowRuns.build((add) {
    add(1, kind: const MzTableRowKind.group(level: 0));
    add(1, kind: const MzTableRowKind.group(level: 1));
    add(3);
    add(60, level: 1);
    add(200, level: 0);
  });
  for (final runs in [true, false]) {
    for (final pins in [false, true]) {
      testWidgets('a group row pins as far as its own rows go, '
          '${runs ? 'by runs' : 'row by row'}'
          '${pins ? ', beside a row that pins' : ''}', (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await pumpTable(
          tester,
          MzTable(
            delegate: MzTableBuilderDelegate(
              rowCount: returning.rowCount,
              rowRuns: runs ? returning : null,
              rowKindAt: runs ? null : returning.kindAt,
              groupRowOf: runs ? null : returning.groupRowOf,
              specialRowBuilder: (_, _, _) => const SizedBox(height: 30),
            ),
            header: null,
            itemExtent: 30,
            columns: [MzColumn(id: 'a', title: 'A', text: (i) => '$i')],
            grouping: const MzTableGrouping(),
            pinning: MzTablePinning(
              rowPin: pins
                  ? (row) => row == 10 || row == 100
                        ? const MzRowPin.leading()
                        : null
                  : null,
            ),
            verticalDetails: ScrollableDetails.vertical(controller: controller),
          ),
        );
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        List<int> held() => [
          for (final MapEntry(key: slot, value: box)
              in render.itemChildren.entries)
            if (slot * 30 - controller.offset case final natural
                when natural < 0 &&
                    box.localToGlobal(Offset.zero).dy > -30 &&
                    box.localToGlobal(Offset.zero).dy > natural + 1)
              slot,
        ]..sort();
        Future<List<int>> heldAt(double offset) async {
          controller.jumpTo(offset);
          await tester.pump();
          return held();
        }

        expect(await heldAt(70), [0, 1]);
        expect(await heldAt(900), [0, if (pins) 10]);
        expect(await heldAt(2400), isEmpty);
        expect(await heldAt(3100), [if (pins) 100]);
        expect(await heldAt(5000), [if (pins) 100]);
      });
    }
  }

  testWidgets('new rows of runs, and an open detail, ask for the rows on '
      'screen alone', (tester) async {
    const groups = 100;
    const size = 1000;
    var asked = 0;
    MzTableRowRuns runsOf({required bool open}) => MzTableRowRuns.build((add) {
      for (var g = 0; g < groups; g++) {
        add(1, kind: const MzTableRowKind.group(level: 0));
        if (g > 0 || open) add(size);
      }
    });
    Widget table(MzTableRowRuns runs, {Set<Object> expanded = const {}}) =>
        MzTable(
          delegate: _Asked(runs, () => asked++),
          itemExtent: 30,
          columns: [MzColumn(id: 'a', title: 'A', text: (i) => '$i')],
          grouping: const MzTableGrouping(),
          rowDetails: MzRowDetails(
            expanded: expanded,
            builder: (_, _) => const SizedBox(height: 50),
          ),
        );
    Future<int> askedBy(Widget table) async {
      asked = 0;
      await pumpTable(tester, table);
      return asked;
    }

    final closed = runsOf(open: false);
    final opened = runsOf(open: true);
    expect(await askedBy(table(closed)), lessThan(300));
    expect(await askedBy(table(opened)), lessThan(300));
    expect(await askedBy(table(opened, expanded: {50000})), lessThan(300));
    expect(await askedBy(table(opened, expanded: {50000, 7})), lessThan(300));
    expect(await askedBy(table(closed)), lessThan(300));
  });

  testWidgets('rows that are gone are asked for no group as their words '
      'change', (tester) async {
    Widget table(List<MzTableRowKind> kinds) => MzTable(
      delegate: MzTableBuilderDelegate(
        rowCount: kinds.length,
        rowRuns: rowRunsOf(kinds),
      ),
      itemExtent: 30,
      semantics: const MzTableSemanticsResolver.identifiers(_id),
      columns: [MzColumn(id: 'a', title: 'A', text: (i) => '$i')],
      grouping: const MzTableGrouping(),
    );
    final handle = tester.ensureSemantics();
    const group = MzTableRowKind.group(level: 0);
    await pumpTable(
      tester,
      table([group, ...List.filled(5, MzTableRowKind.row)]),
    );
    await pumpTable(tester, table([group, MzTableRowKind.row]));
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('without a key index, the open rows are found in one search '
      'each time the rows or the open keys change', (tester) async {
    const count = 5000;
    var keysRead = 0;
    Widget table(Set<Object> open, {int version = 0}) => MzTable(
      delegate: MzTableBuilderDelegate(
        rowCount: count,
        dataVersion: version,
        rowKey: (i) {
          keysRead++;
          return 'k$i';
        },
      ),
      itemExtent: 30,
      columns: [MzColumn(id: 'a', title: 'A', text: (i) => '$i')],
      rowDetails: MzRowDetails(
        expanded: open,
        builder: (_, _) => const SizedBox(height: 50),
      ),
    );
    Future<int> readBy(Widget table) async {
      keysRead = 0;
      await pumpTable(tester, table);
      return keysRead;
    }

    double end() => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .maxScrollExtent;

    expect(await readBy(table({})), lessThan(200));
    final closed = end();
    final open = <Object>{'k3', 'k4000', 'gone'};
    expect(await readBy(table(open)), inInclusiveRange(count, count + 200));
    // Row 4000 is measured only once it shows: one row on screen grew.
    expect(end(), greaterThan(closed));
    expect(await readBy(table({...open})), lessThan(200));
    expect(
      await readBy(table(open, version: 1)),
      inInclusiveRange(count, count + 200),
    );
    expect(await readBy(table({}, version: 1)), lessThan(200));
    expect(end(), closed);
  });
}

String? _id(MzTableSemanticTarget target) => 'x';

class _Asked extends MzTableDelegate {
  _Asked(this.rowRuns, this.onAsked);

  final VoidCallback onAsked;

  @override
  final MzTableRowRuns rowRuns;

  @override
  int get rowCount => rowRuns.rowCount;

  @override
  Object? get dataVersion => 0;

  @override
  Object rowKey(int index) => index;

  @override
  int? indexOfRowKey(Object key) => key as int;

  @override
  MzTableRowKind rowKindAt(int index) {
    onAsked();
    return super.rowKindAt(index);
  }

  @override
  Widget buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => const SizedBox(height: 30);
}
