import 'dart:math' as math;

import 'package:mz_collection/src/structure/item_forest.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

/// The items of [forest] with their levels, those below [closed] left out.
List<(int, int)> _walk(ItemForest forest, [Set<int> closed = const {}]) {
  final walk = forest.walk();
  final items = <(int, int)>[];
  while (walk.moveNext()) {
    items.add((walk.index, walk.level));
    if (closed.contains(walk.index)) walk.skipChildren();
  }
  return items;
}

ItemForest _forest(List<int> parents) =>
    ItemForest(parents.length, (index) => parents[index]);

/// What [_walk] gives, by the words of the class: root after root.
List<(int, int)> _expected(List<int> parents, Set<int> closed) {
  final above = [
    for (final (i, parent) in parents.indexed)
      if (parent == i) -1 else parent,
  ];
  bool isUnderRoot(int index) {
    var at = index;
    for (var steps = 0; steps <= above.length; steps++) {
      if (above[at] < 0) return true;
      at = above[at];
    }
    return false;
  }

  for (var i = 0; i < above.length; i++) {
    if (!isUnderRoot(i)) above[i] = -1;
  }
  final result = <(int, int)>[];
  void add(int parent, int level) {
    for (var i = 0; i < above.length; i++) {
      if (above[i] != parent) continue;
      result.add((i, level));
      if (!closed.contains(i)) add(i, level + 1);
    }
  }

  add(-1, 0);
  return result;
}

void main() {
  test('walks parents before their children, in the order of the list', () {
    final forest = _forest([-1, 0, 1, 0, -1, 4]);
    expect(_walk(forest), [(0, 0), (1, 1), (2, 2), (3, 1), (4, 0), (5, 1)]);
    expect(_walk(forest, {1, 4}), [(0, 0), (1, 1), (3, 1), (4, 0)]);
    expect(
      [for (var i = 0; i < 6; i++) forest.hasChildren(i)],
      [
        true,
        true,
        false,
        false,
        true,
        false,
      ],
    );
  });

  test('walks no items and no children', () {
    expect(_forest([]).walk().moveNext(), isFalse);
    expect(_forest([-1]).walkBelow(0).moveNext(), isFalse);
  });

  test('the first item of a cycle becomes a root', () {
    // 1 -> 3 -> 2 -> 1, with 4 below 2; 0 is its own parent.
    final forest = _forest([0, 3, 1, 2, 2]);
    expect(_walk(forest), [(0, 0), (1, 0), (2, 1), (3, 2), (4, 2)]);
    expect(forest.parentOf(0), -1);
    expect(forest.parentOf(1), -1);
    expect(forest.parentOf(3), 2);
  });

  test('a long chain below a cycle is read once', () {
    const count = 200000;
    // Each item is below the next one, the last two below each other.
    final forest = _forest([
      for (var i = 0; i < count - 1; i++) i + 1,
      count - 2,
    ]);
    expect(_walk(forest).where((item) => item.$2 > 0), [(count - 1, 1)]);
  });

  test('walks random forests as their definition says', () {
    for (final seed in fuzzSeeds(400)) {
      final random = math.Random(seed);
      final count = random.nextInt(14);
      final parents = [
        for (var i = 0; i < count; i++) random.nextInt(count + 1) - 1,
      ];
      final closed = {
        for (var i = 0; i < count; i++)
          if (random.nextInt(4) == 0) i,
      };
      final forest = _forest(parents);
      final reason = 'seed $seed: $parents, closed $closed';
      expect(_walk(forest, closed), _expected(parents, closed), reason: reason);

      final all = _expected(parents, const {});
      for (final (at, (index, level)) in all.indexed) {
        final walk = forest.walkBelow(index);
        final below = <(int, int)>[];
        while (walk.moveNext()) {
          below.add((walk.index, walk.level + level + 1));
        }
        expect(
          below,
          all.skip(at + 1).takeWhile((item) => item.$2 > level),
          reason: '$reason, below $index',
        );
      }
    }
  });
}
