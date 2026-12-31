// The drop geometry's sorted-set helpers, on an explicit list and on an
// MzIndexRange (a run read in O(1)), and where rows and sections land.

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/reorder/drop_geometry.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_rows.dart';

MzSliverIndex _index(List<MzSliverItemKind> kinds) =>
    testIndex(itemCount: kinds.length, kindAt: (i) => kinds[i]);

/// Headers, footers and rows in any order, a third of the headers and footers
/// with `closes`. A pinned footer needs a pinned header, so all of a list pin
/// or none does.
List<MzSliverItemKind> _randomKinds(math.Random random) {
  final pinned = random.nextBool();
  return List.generate(3 + random.nextInt(12), (_) {
    final level = random.nextInt(3);
    final closes = random.nextInt(3) == 0 ? random.nextInt(level + 1) : null;
    return switch (random.nextInt(6)) {
      0 || 1 => .header(level: level, pinned: pinned, closes: closes),
      2 => .footer(level: level, pinned: pinned, closes: closes),
      3 => .itemAt(level),
      _ => .item,
    };
  });
}

void main() {
  test('an MzIndexRange holds its run and nothing else', () {
    final run = MzIndexRange(3, 4);
    expect(run, [3, 4, 5, 6]);
    expect(run.contains(3), isTrue);
    expect(run.contains(7), isFalse);
    expect(() => run[4], throwsRangeError);
    expect(() => run[0] = 1, throwsUnsupportedError);
  });

  test('skipRun steps past the whole run a value is in', () {
    for (final sorted in [
      const [2, 3, 4, 7, 8, 10],
      MzIndexRange(2, 3),
    ]) {
      expect(MzDropGeometry.skipRun(sorted, 3, -1), 1);
      expect(MzDropGeometry.skipRun(sorted, 3, 1), 5);
      expect(MzDropGeometry.skipRun(sorted, 1, -1), 1);
      expect(MzDropGeometry.skipRun(sorted, 5, 1), 5);
    }
    expect(MzDropGeometry.skipRun(const [2, 3, 4, 7, 8, 10], 8, -1), 6);
    expect(MzDropGeometry.skipRun(const [2, 3, 4, 7, 8, 10], 7, 1), 9);
    expect(MzDropGeometry.skipRun(const [2, 3, 4, 7, 8, 10], 10, 1), 11);
  });

  test('countBelow counts the values under one', () {
    expect(MzDropGeometry.countBelow(const [1, 4, 9], 4), 1);
    expect(MzDropGeometry.countBelow(const [1, 4, 9], 10), 3);
    expect(MzDropGeometry.countBelow(MzIndexRange(100, 50000), 120), 20);
  });

  test('dragSetFrom takes a range that holds the item as it is', () {
    final run = MzIndexRange(5, 10);
    expect(MzDropGeometry.dragSetFrom(run, 7, 100), same(run));
    // Out of the list, or not holding the item: the explicit path.
    expect(MzDropGeometry.dragSetFrom(run, 2, 100), [2, ...run]);
    expect(MzDropGeometry.dragSetFrom(run, 7, 10), [5, 6, 7, 8, 9]);
  });

  test('sectionOfGap returns null after an orphan footer', () {
    final idx = testIndex(
      itemCount: 3,
      kindAt: (i) => i == 0
          ? const MzSliverItemKind.footer(level: 0)
          : MzSliverItemKind.item,
    );
    expect(MzDropGeometry.sectionOfGap(idx, 2, 0), isNull);
  });

  test(
    'sectionMoveTargets backward scan skips loose sections when rejected',
    () {
      // 3 level-0 loose headers, with nested level-1 loose headers inside.
      final idx = testIndex(
        itemCount: 10,
        kindAt: (i) => switch (i) {
          0 || 4 || 8 => const MzSliverItemKind.header(level: 0, pinned: false),
          1 || 5 || 9 => const MzSliverItemKind.header(level: 1, pinned: false),
          _ => MzSliverItemKind.item,
        },
      );
      // Reject boundaries >= 4 so backward scan from header 9 steps across
      // loose section 8 -> 4 -> 0 (exercising hi = sec - 1 loop continuation).
      final targets = MzDropGeometry.sectionMoveTargets(
        idx,
        9,
        accepts: (to, _) => to == 1,
      );
      expect(targets?.up, 1);
      expect(targets?.start, 1);
    },
  );

  test('a section moves beside a header that closes it, not into another', () {
    final idx = testIndex(
      itemCount: 9,
      kindAt: (i) => switch (i) {
        0 || 8 => const MzSliverItemKind.header(level: 0),
        1 || 6 => const MzSliverItemKind.header(level: 1),
        3 => const MzSliverItemKind.header(level: 2),
        4 => const MzSliverItemKind.header(level: 2, closes: 1),
        _ => MzSliverItemKind.item,
      },
    );
    // Before the section at 1, not before the header at 3 inside it.
    expect(MzDropGeometry.sectionMoveTargets(idx, 4), (
      up: 1,
      start: 0,
      down: 6,
      end: 7,
    ));
    expect(MzDropGeometry.sectionOfGap(idx, 4, 3), 0);
    expect(
      MzDropGeometry.sectionBoundaryGap(idx, 4, 2, sectionEnd: 6, strict: true),
      4,
    );
    // Right before the header at 4, which ends the section in front of it.
    expect(MzDropGeometry.sectionMoveTargets(idx, 6)?.up, 4);
  });

  test('a section moves before a footer that closes every section', () {
    for (final level in [0, 1]) {
      for (final pinned in [true, false]) {
        final kinds = [
          if (level == 1) MzSliverItemKind.header(level: 0, pinned: pinned),
          for (var i = 0; i < 2; i++) ...[
            MzSliverItemKind.header(level: level, pinned: pinned),
            MzSliverItemKind.item,
          ],
          MzSliverItemKind.footer(level: level, pinned: pinned, closes: level),
        ];
        // The first section goes behind the second, before the footer.
        final moves = MzDropGeometry.sectionMoveTargets(_index(kinds), level);
        expect(moves?.down, level + 2, reason: 'level $level, pinned $pinned');
      }
    }
  });

  test('a section moves to the nearest place its header stays beside', () {
    for (final seed in fuzzSeeds(600)) {
      final kinds = _randomKinds(math.Random(seed));
      final index = _index(kinds);
      for (final (header, kind) in kinds.indexed) {
        if (!kind.isHeader) continue;
        final end = index.sectionEndOf(header);
        bool lands(int gap) =>
            gap == kinds.length ||
            !kinds[gap].isItem && kinds[gap].endsFrom! <= kind.endsFrom!;
        final before = [for (var g = 0; g < header; g++) g].where(lands);
        final after = [
          for (var g = end + 1; g <= kinds.length; g++) g - (end - header),
        ].where((to) => lands(to + end - header));
        expect(MzDropGeometry.sectionMoveTargets(index, header), (
          up: before.lastOrNull,
          start: before.firstOrNull,
          down: after.firstOrNull,
          end: after.lastOrNull,
        ), reason: 'seed $seed: header $header of $kinds');
      }
    }
  });

  test('a row dropped after a footer of no section stays in the open one', () {
    for (final pinned in [true, false]) {
      final open = _index([
        .header(level: 0, pinned: pinned),
        .item,
        .footer(level: 1, pinned: pinned),
        .item,
      ]);
      expect(MzDropGeometry.sectionOfGap(open, 1, 2), 0);

      final ended = _index([
        .header(level: 0, pinned: pinned),
        .header(level: 1, pinned: pinned),
        .item,
        .footer(level: 1, pinned: pinned, closes: 1),
        .item,
      ]);
      expect(MzDropGeometry.sectionOfGap(ended, 2, 3), 0);
    }
  });

  test('a drop names the section its item is in then', () {
    for (final seed in fuzzSeeds(600)) {
      final kinds = _randomKinds(math.Random(seed));
      final index = _index(kinds);
      for (var gap = 1; gap <= kinds.length; gap++) {
        expect(
          MzDropGeometry.sectionOfGap(index, -1, gap - 1),
          _index([...kinds]..insert(gap, .item)).sectionOf(gap),
          reason: 'seed $seed: a row at gap $gap of $kinds',
        );
      }
    }
  });

  test('a section move names the section it is in then', () {
    for (final seed in fuzzSeeds(600)) {
      final kinds = _randomKinds(math.Random(seed));
      final index = _index(kinds);
      for (final (header, kind) in kinds.indexed) {
        if (!kind.isHeader) continue;
        final end = index.sectionEndOf(header);
        final section = [for (var i = header; i < end; i++) i];
        final targets = MzDropGeometry.sectionMoveTargets(index, header)!;
        for (final to in {
          ?targets.up,
          ?targets.start,
          ?targets.down,
          ?targets.end,
        }) {
          final drop = MzDropGeometry.drop(
            from: header,
            indices: section,
            gap: to < header ? to : to + section.length,
            itemCount: kinds.length,
            index: index,
          );
          final order = [for (var i = 0; i < kinds.length; i++) i]
            ..removeRange(header, end)
            ..insertAll(to, section);
          final now = _index([for (final i in order) kinds[i]]).sectionOf(to);
          expect(
            drop.sectionIndex,
            now == null ? null : order[now],
            reason: 'seed $seed: header $header of $kinds to $to',
          );
        }
      }
    }
  });
}
