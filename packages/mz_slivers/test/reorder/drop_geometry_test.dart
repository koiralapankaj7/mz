// The drop geometry's sorted-set helpers, on an explicit list and on an
// MzIndexRange (a run read in O(1)).

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/reorder/drop_geometry.dart';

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
    final idx = MzSliverIndex.compileKinds(
      itemCount: 3,
      kindAt: (i) => i == 0
          ? const MzSliverItemKind.footer(level: 0)
          : MzSliverItemKind.item,
    );
    expect(MzDropGeometry.sectionOfGap(idx, 2, 0), isNull);
  });

  test('findSectionEndByDelegate handles empty nested section and cycle', () {
    // Nested empty section at index 1 inside level-0 section 0:
    // index 2 belongs to section 0 (not 1), so end of section 1 is 2.
    final nested = MzSliverChildBuilderDelegate(
      builder: (_, _) => const SizedBox(),
      childCount: 4,
      itemExtent: 40,
      itemKindBuilder: (i) => switch (i) {
        0 => const MzSliverItemKind.header(level: 0),
        1 => const MzSliverItemKind.header(level: 1),
        _ => MzSliverItemKind.item,
      },
      itemSectionBuilder: (i) => switch (i) {
        0 => null,
        _ => 0,
      },
    );
    expect(MzDropGeometry.findSectionEndByDelegate(nested, 1, 4), 2);

    // Malformed self-cycle in sectionOf returns null (falls back safely).
    final cyclic = MzSliverChildBuilderDelegate(
      builder: (_, _) => const SizedBox(),
      childCount: 4,
      itemExtent: 40,
      itemKindBuilder: (i) => i == 0
          ? const MzSliverItemKind.header(level: 0)
          : MzSliverItemKind.item,
      itemSectionBuilder: (i) => i == 0 ? null : i,
    );
    expect(MzDropGeometry.findSectionEndByDelegate(cyclic, 0, 4), isNull);
  });

  test(
    'sectionMoveTargets backward scan skips loose sections when rejected',
    () {
      // 3 level-0 loose headers, with nested level-1 loose headers inside.
      final idx = MzSliverIndex.compileKinds(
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
}
