// Rows whose first screen says nothing about the rest: a jump lands on a view
// full of rows in one frame, with one scroll correction and one estimate, and
// under a parent that takes no correction no estimate moves the rows shown.
@TestOn('vm')
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

RenderMzSliver _renderOf(WidgetTester t) =>
    t.renderObject<RenderMzSliver>(find.byType(MzSliver, skipOffstage: false));

/// The rows of the view that are not there, by the list's own positions.
List<int> _missing(RenderMzSliver list) {
  final start = list.constraints.scrollOffset;
  final end = start + list.constraints.remainingPaintExtent;
  return [
    for (var i = 0; i < list.items.placedBefore; i++)
      if (list.items.offsetAt(i) < end - 0.01 &&
          list.items.offsetAt(i) + list.items.extentAt(i) > start + 0.01 &&
          list.itemChildren[i] == null)
        i,
  ];
}

void main() {
  for (final (tall, count) in [(12, 20000), (40, 2000)]) {
    testWidgets('$tall rows of 400 px before $count of 1 px', (t) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await t.pumpWidget(
        testHost(controller: controller, [
          MzSliver.builder(
            itemCount: count,
            itemBuilder: (_, i) => SizedBox(height: i < tall ? 400 : 1),
          ),
        ]),
      );
      final list = _renderOf(t);
      controller.jumpTo(controller.position.maxScrollExtent / 2);
      await t.pump();
      expect(t.takeException(), isNull);
      expect(_missing(list), isEmpty);
      expect(list.debugMostCorrections, 1);
    });
  }

  testWidgets('a jump takes one estimate, or none that would move the rows', (
    t,
  ) async {
    for (final seed in fuzzSeeds(40)) {
      final random = Random(seed);
      final corrected = random.nextBool();
      // The first screens, and the rows after them.
      final near = 5 + random.nextInt(300);
      final far = 5 + random.nextInt(300);
      final turn = 5 + random.nextInt(40);
      final extents = [
        for (var i = 0; i < 3000; i++)
          (i < turn ? near : far) * (0.5 + random.nextDouble()),
      ];
      final controller = ScrollController();
      final sliver = MzSliver.builder(
        itemCount: extents.length,
        layout: MzMasonryLayout.count(crossAxisCount: 1 + random.nextInt(3)),
        itemBuilder: (_, i) => SizedBox(height: extents[i]),
      );
      await t.pumpWidget(
        testHost(controller: controller, [
          if (corrected)
            sliver
          else
            SliverConstrainedCrossAxis(maxExtent: 500, sliver: sliver),
        ]),
      );
      final list = _renderOf(t);
      for (var step = 0; step < 5; step++) {
        final where =
            'seed $seed step $step ${corrected ? '' : 'without corrections'}';
        final estimates = list.debugFullLayouts;
        controller.jumpTo(
          controller.position.maxScrollExtent * random.nextDouble(),
        );
        await t.pump();
        expect(t.takeException(), isNull, reason: where);
        expect(_missing(list), isEmpty, reason: where);
        expect(
          list.debugFullLayouts - estimates,
          lessThanOrEqualTo(1),
          reason: where,
        );
      }
      expect(list.debugMostCorrections, lessThanOrEqualTo(2), reason: '$seed');
      await t.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });
}
