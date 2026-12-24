// A reveal among pinned headers and footers of nested sections: the item ends
// up between the pins that show once it is there, in one frame, with rows all
// over the view.
@TestOn('vm')
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

/// The rows on screen by index, with where they are.
Map<int, Rect> _shown(WidgetTester t, double height) => {
  for (final e in find.byType(Text).evaluate())
    if (t.getRect(find.byWidget(e.widget)) case final rect
        when rect.bottom > 0.01 && rect.top < height - 0.01)
      int.parse((e.widget as Text).data!): rect,
};

/// Where no row shows in a view [height] tall, or null.
String? _gap(Iterable<Rect> rows, double height) {
  var covered = 0.0;
  for (final row in rows.toList()..sort((a, b) => a.top.compareTo(b.top))) {
    if (row.top > covered + 0.1) return 'nothing at $covered..${row.top}';
    covered = max(covered, row.bottom);
  }
  return covered < height - 0.1 ? 'nothing from $covered' : null;
}

void main() {
  testWidgets('a pinned footer revealed at the end of the view stays there', (
    t,
  ) async {
    final key = GlobalKey<MzSliverState>();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await t.pumpWidget(
      testHost(controller: controller, width: 300, height: 600, [
        MzSliver.builder(
          key: key,
          itemCount: 60,
          itemKindBuilder: (i) => switch (i % 30) {
            0 => const .header(level: 0),
            29 => const .footer(level: 0),
            _ => MzSliverItemKind.item,
          },
          itemExtentBuilder: (_) => 40,
          itemBuilder: (_, i) => Text('$i'),
        ),
      ]),
    );
    for (final alignment in [null, 1.0]) {
      controller.jumpTo(0);
      await t.pump();
      key.currentState!.revealIndex(29, alignment: alignment).ignore();
      await t.pump();
      expect(controller.offset, 30 * 40 - 600, reason: 'alignment $alignment');
      expect(_shown(t, 600)[29]!.bottom, 600);
    }
  });

  testWidgets('random reveals land between the pins', (t) async {
    for (final seed in fuzzSeeds(150)) {
      final random = Random(seed);
      final height = 200.0 + random.nextInt(400);
      final kinds = <MzSliverItemKind>[];
      void items(int most) => kinds.addAll(
        List.filled(random.nextInt(most), MzSliverItemKind.item),
      );
      while (kinds.length < 50) {
        kinds.add(const .header(level: 0));
        for (var k = random.nextInt(3); k > 0; k--) {
          kinds.add(const .header(level: 1));
          items(9);
          if (random.nextBool()) kinds.add(const .footer(level: 1));
        }
        items(25);
        if (random.nextBool()) kinds.add(const .footer(level: 0));
      }
      final extents = [
        for (final kind in kinds) 10.0 + random.nextInt(kind.isItem ? 120 : 30),
      ];
      final key = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      await t.pumpWidget(
        testHost(
          controller: controller,
          width: 300,
          height: height,
          cacheExtent: random.nextBool() ? 0 : null,
          [
            MzSliver.builder(
              key: key,
              itemCount: kinds.length,
              itemKindBuilder: (i) => kinds[i],
              itemBuilder: (_, i) =>
                  SizedBox(height: extents[i], child: Text('$i')),
            ),
          ],
        ),
      );
      final render = t.renderObject<RenderMzSliver>(find.byType(MzSliver));
      for (var step = 0; step < 4; step++) {
        final item = random.nextInt(kinds.length);
        final alignment = const [null, null, 0.0, 1.0][random.nextInt(4)];
        final where = 'seed $seed step $step item $item at $alignment';
        key.currentState!.revealIndex(item, alignment: alignment).ignore();
        await t.pump();
        expect(t.takeException(), isNull, reason: where);
        final shown = _shown(t, height);
        if (controller.position.maxScrollExtent > 0) {
          expect(_gap(shown.values, height), isNull, reason: where);
        }
        final start = render.activeLeadingExtent;
        final end = height - render.activeTrailingExtent;
        final row = shown[item];
        expect(row, isNotNull, reason: where);
        if (alignment == 1 &&
            controller.offset > 0 &&
            controller.offset < controller.position.maxScrollExtent &&
            row!.height <= end - start) {
          expect(
            [
              for (final MapEntry(key: i, value: rect) in shown.entries)
                if (rect.top > row.bottom - 0.6 &&
                    rect.top < end - 0.6 &&
                    !kinds[i].isFooter)
                  i,
            ],
            isEmpty,
            reason: 'only footers below, $where',
          );
        }
        if (render.pinnedHeaders.contains(item) ||
            render.pinnedFooters.contains(item) ||
            row!.height > end - start) {
          continue;
        }
        expect(row.top, greaterThan(start - 0.6), reason: where);
        expect(row.bottom, lessThan(end + 0.6), reason: where);
      }
      await t.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });
}
