// The view scrolls up through the sections of a masonry whose tiles above were
// never laid out, from a jump into its middle. The tiles on screen keep their
// columns, move with the scroll while the tiles above them in their section can
// make room, and move against each other by less than two tiles where they
// cannot. Every tile on screen is built.
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

const _viewport = 600.0;

void main() {
  testWidgets('tiles on screen keep their columns as those above them are '
      'measured', (tester) async {
    await _expectNothingWrong(tester, fuzzSeeds(40));
  });

  testWidgets('also when those above make room again and again', (
    tester,
  ) async {
    await _expectNothingWrong(tester, [26000224, 26000229, 26200235]);
  });
}

Future<void> _expectNothingWrong(WidgetTester tester, List<int> seeds) async {
  final wrong = <String>[];
  for (final seed in seeds) {
    if (await _scrollUp(tester, seed) case final found?) {
      wrong.add('seed $seed: $found');
    }
  }
  expect(wrong, isEmpty, reason: '${wrong.length} seeds');
}

/// What went wrong first on the way up from the middle of a masonry, or null.
Future<String?> _scrollUp(WidgetTester tester, int seed) async {
  final random = math.Random(seed);
  final perSection = 8 + random.nextInt(random.nextBool() ? 20 : 200);
  final heights = [for (var i = 0; i < 900; i++) 20.0 + random.nextInt(220)];
  final spacing = random.nextInt(3) * 4.0;
  final tallest = heights.reduce(math.max) + spacing;
  final controller = ScrollController();
  await tester.pumpWidget(
    testHost(
      [
        MzSliver.builder(
          itemCount: heights.length,
          layout: MzMasonryLayout.count(
            crossAxisCount: 2 + random.nextInt(3),
            mainAxisSpacing: spacing,
          ),
          itemKindBuilder: (i) => i % perSection == 0
              ? const MzSliverItemKind.header(level: 0)
              : MzSliverItemKind.item,
          itemBuilder: (_, i) => SizedBox(height: heights[i]),
        ),
      ],
      controller: controller,
      height: _viewport,
    ),
  );
  final list = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
  final items = list.items;
  // The tiles on screen, by index: their columns and their places in the view.
  Map<int, (double, double)> shown() => {
    for (final i in list.itemChildren.keys)
      if (i % perSection != 0 &&
          items.offsetAt(i) < controller.offset + _viewport &&
          items.offsetAt(i) + items.extentAt(i) > controller.offset)
        i: (items.crossOffsetOf(i), items.offsetAt(i) - controller.offset),
  };
  // Whether an estimate above the tiles on screen in the section of [index] can
  // give more than a pixel in every column.
  bool hasRoom(int index, Iterable<int> onScreen) {
    final columns = <double, bool>{};
    for (var i = index - index % perSection + 1; i < onScreen.last; i++) {
      final gives = items.estimatedAt(i) && items.extentAt(i) > 1.001;
      columns.update(
        items.crossOffsetOf(i),
        (known) => known || gives,
        ifAbsent: () => gives,
      );
    }
    return columns.values.every((gives) => gives);
  }

  controller.jumpTo(controller.position.maxScrollExtent / 2);
  await tester.pump();
  String? found;
  while (found == null && controller.offset > 0) {
    final before = shown();
    final by = math.min(10.0 + random.nextInt(60), controller.offset);
    controller.jumpTo(controller.offset - by);
    await tester.pump();
    final now = shown();
    final stayed = [...now.keys.where(before.containsKey)]..sort();
    final moves = [for (final i in stayed) now[i]!.$2 - before[i]!.$2 - by];
    for (final i in stayed) {
      if (now[i]!.$1 != before[i]!.$1) found = 'tile $i changed its column';
    }
    if (moves.isNotEmpty) {
      final most = moves.reduce(math.max);
      final least = moves.reduce(math.min);
      if (most - least > 2 * tallest) {
        found = '$stayed moved apart by ${most - least}';
      }
      final sections = {for (final i in stayed) i ~/ perSection};
      if (math.max(most, -least) > 0.5 &&
          controller.offset > 0 &&
          sections.length == 1 &&
          hasRoom(stayed.first, stayed)) {
        found = '$stayed moved by $moves with room above them';
      }
    }
    final start = controller.offset;
    for (var i = 0; i < items.placedBefore && found == null; i++) {
      if (items.offsetAt(i) < start + _viewport &&
          items.offsetAt(i) + items.extentAt(i) > start &&
          list.itemChildren[i] == null) {
        found = 'tile $i is missing';
      }
    }
    if (found != null) found = '$found at ${controller.offset}';
  }
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
  return found;
}
