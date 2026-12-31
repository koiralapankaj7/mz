// A masonry whose tiles on screen kept their columns as tiles above came back
// at other heights, so that its columns no longer end as a fresh layout would
// place them. A drop leaves every tile where the drag showed it, also back at
// the place it came from, and among tiles of one height.
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/reorder/paint_state.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

const _count = 150;

void main() {
  testWidgets('a tile lands where the drag showed it', (tester) async {
    final wrong = <String>[];
    for (final seed in fuzzSeeds(60)) {
      if (await _drops(tester, seed) case final found?) {
        wrong.add('seed $seed: $found');
      }
    }
    expect(wrong, isEmpty, reason: '${wrong.length} seeds');
  });
}

/// The first drop that leaves a tile elsewhere than shown before, or null.
Future<String?> _drops(WidgetTester tester, int seed) async {
  final random = math.Random(seed);
  final step = random.nextBool() ? 1 : 65;
  double height() => 40.0 + random.nextInt(260 ~/ step) * step;
  final heights = [for (var i = 0; i < _count; i++) ValueNotifier(height())];
  final ids = [for (var i = 0; i < _count; i++) i];
  final perSection = 30 + random.nextInt(100);
  bool isHeader(int i) => ids[i] % perSection == 0;
  final columns = 2 + random.nextInt(3);
  final controller = ScrollController();
  Future<void> show() => tester.pumpWidget(
    testHost(
      [
        MzSliver.builder(
          itemCount: _count,
          dataVersion: ids.join(','),
          layout: MzMasonryLayout.count(crossAxisCount: columns),
          itemKindBuilder: (i) =>
              isHeader(i) ? const .header(level: 0, pinned: false) : .item,
          findChildIndexCallback: (key) =>
              ids.indexOf((key as ValueKey<int>).value),
          itemBuilder: (_, i) => ValueListenableBuilder(
            key: ValueKey(ids[i]),
            valueListenable: heights[ids[i]],
            builder: (_, height, _) => SizedBox(height: height),
          ),
        ),
      ],
      controller: controller,
      height: 600,
    ),
  );
  await show();
  final sliver = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
  final paint = MzSliverReorderPaint(sliver);
  final items = sliver.items;
  Offset placeOf(int i) => Offset(items.crossOffsetOf(i), items.offsetAt(i));
  // Every tile is measured on the way down: none above can make room.
  final position = controller.position;
  final end = 1000.0 + random.nextInt(4000);
  while (position.pixels < math.min(end, position.maxScrollExtent)) {
    controller.jumpTo(
      math.min(position.pixels + 300, position.maxScrollExtent),
    );
    await tester.pump();
  }
  String? found;
  for (var round = 0; round < 6 && found == null; round++) {
    for (var k = 0; k < 6; k++) {
      final first = sliver.itemChildren.keys.reduce(math.min);
      for (var i = math.max(0, first - 6); i < first; i++) {
        heights[ids[i]].value = height();
      }
      final by = k.isEven ? -200.0 : 200.0;
      controller.jumpTo(
        (position.pixels + by).clamp(0, position.maxScrollExtent),
      );
      await tester.pump();
    }
    // Those still away come back as they were, in the frame of the drop.
    for (var i = 0; i < _count; i++) {
      if (!sliver.itemChildren.containsKey(i) && !items.estimatedAt(i)) {
        heights[ids[i]].value = items.extentAt(i);
      }
    }
    final mounted = [
      for (final MapEntry(key: i, value: child) in sliver.itemChildren.entries)
        if (child.hasSize) i,
    ]..sort();
    final tiles = [
      for (final i in mounted)
        if (!isHeader(i)) i,
    ];
    final from = tiles[random.nextInt(tiles.length)];
    final to = random.nextBool() ? from : tiles[random.nextInt(tiles.length)];
    final shifts = paint.reflowShifts(from, to > from ? to + 1 : to, mounted)!;
    paint.endPreview();
    final shown = {for (final i in mounted) ids[i]: placeOf(i) + shifts[i]!};
    ids.insert(to, ids.removeAt(from));
    await show();
    for (final MapEntry(key: id, value: place) in shown.entries) {
      final by = placeOf(ids.indexOf(id)) - place;
      if (by.distance > 0.5) {
        found ??= 'round $round, $from to $to: tile $id moved by $by';
      }
    }
  }
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
  for (final height in heights) {
    height.dispose();
  }
  return found;
}
