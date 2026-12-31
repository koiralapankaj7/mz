// Rows whose first screen says nothing about the rest: a jump lands on a view
// full of rows in one frame, with one scroll correction and one estimate, and
// under a parent that takes no correction no estimate moves the rows shown:
// only a view of other rows than before takes a new one.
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

// The rows in the view that are not built, and -1 for a list that ends above
// the view.
List<int> _missing(RenderMzSliver list) {
  final start = list.constraints.scrollOffset;
  final end = start + list.constraints.remainingPaintExtent;
  return [
    if (list.items.totalExtent <= start) -1,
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

  final parents = <String, Widget Function(Widget)>{
    'SliverConstrainedCrossAxis': (list) =>
        SliverConstrainedCrossAxis(maxExtent: 500, sliver: list),
    'SliverCrossAxisGroup': (list) => SliverCrossAxisGroup(slivers: [list]),
  };
  for (final MapEntry(key: parent, value: within) in parents.entries) {
    group('in a $parent', () {
      Future<(ScrollController, RenderMzSliver)> pump(
        WidgetTester t,
        double near,
        double far,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await t.pumpWidget(
          testHost(controller: controller, [
            within(
              MzSliver.builder(
                itemCount: 3000,
                itemBuilder: (_, i) =>
                    SizedBox(key: ValueKey(i), height: i < 30 ? near : far),
              ),
            ),
          ]),
        );
        return (controller, _renderOf(t));
      }

      /// The rows on screen with their tops.
      Map<int, double> shown(WidgetTester t, RenderMzSliver list) => {
        for (final i in list.itemChildren.keys)
          if (t.getRect(find.byKey(ValueKey(i))) case final row
              when row.bottom > 0 && row.top < 600)
            i: row.top,
      };

      testWidgets('rows scrolled to after a jump lie at estimates like them', (
        t,
      ) async {
        final (controller, list) = await pump(t, 40, 300);
        controller.jumpTo(controller.position.maxScrollExtent / 2);
        await t.pump();
        final estimate = list.items.estimates.first;
        expect(estimate, greaterThan(100));

        var moved = 0.0;
        for (var step = 0; step < 120; step++) {
          final before = shown(t, list);
          controller.jumpTo(controller.offset - 50);
          await t.pump();
          final now = shown(t, list);
          final row = now.keys.firstWhere(before.containsKey);
          moved += (now[row]! - before[row]! - 50).abs();
          expect(list.items.estimates.first, estimate);
        }
        // The user moves the rows more than they move by themselves.
        expect(moved, lessThan(120 * 50));
      });

      testWidgets('a jump past where lower rows would end shows rows', (
        t,
      ) async {
        final (controller, list) = await pump(t, 300, 40);
        final half = controller.position.maxScrollExtent / 2;
        controller.jumpTo(half);
        await t.pump();
        expect(controller.offset, half);
        expect(_missing(list), isEmpty);
        // The rows in the 250 px of cache before it measured 40 px too.
        expect(shown(t, list).keys.first, closeTo(1500, 250 / 40 + 1));
      });
    });
  }

  testWidgets('a jump past where lower headers would end the list shows rows', (
    t,
  ) async {
    for (final part in [0.5, 0.7, 0.8, 0.9, 0.95]) {
      MzSliverItemKind kind(int i) => switch (i % 5) {
        0 => const .header(level: 0),
        4 => const .footer(level: 0),
        _ => .item,
      };
      final controller = ScrollController();
      await t.pumpWidget(
        testHost(controller: controller, [
          SliverCrossAxisGroup(
            slivers: [
              MzSliver.builder(
                itemCount: 2500,
                itemKindBuilder: kind,
                itemBuilder: (_, i) => SizedBox(
                  height: kind(i).isItem
                      ? 80
                      : i < 40
                      ? 130
                      : 40,
                ),
              ),
            ],
          ),
        ]),
      );
      final offset = controller.position.maxScrollExtent * part;
      controller.jumpTo(offset);
      await t.pump();
      expect(_missing(_renderOf(t)), isEmpty, reason: 'at $part');
      expect(controller.offset, offset);
      await t.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });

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
        expect(
          list.debugFullLayouts - estimates,
          lessThanOrEqualTo(1),
          reason: where,
        );
        // Last rows lower than their estimates end the list above a view at its
        // end. Where no correction may move the view, the physics take it back.
        if (!corrected && list.itemChildren.containsKey(extents.length - 1)) {
          await t.pumpAndSettle();
        }
        expect(_missing(list), isEmpty, reason: where);
      }
      expect(list.debugMostCorrections, lessThanOrEqualTo(2), reason: '$seed');
      await t.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });
}
