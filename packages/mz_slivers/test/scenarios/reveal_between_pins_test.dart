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

  // The first section has no footer, so the total of the list pins under its
  // rows, until the header of the second section enters and the footer of that
  // one takes its place.
  for (final (name, height, item) in [
    ('the last row', 40.0, 12),
    ('a row the total covers in part', 20.0, 11),
  ]) {
    testWidgets('$name before a section with a footer clears the total', (
      t,
    ) async {
      final kinds = <MzSliverItemKind>[
        for (final last in [false, true]) ...[
          const .header(level: 0),
          ...List.filled(12, .item),
          if (last) const .footer(level: 0),
        ],
        const .footer(level: 0),
      ];
      final key = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await t.pumpWidget(
        testHost(controller: controller, width: 300, height: 200, [
          MzSliver.builder(
            key: key,
            itemCount: kinds.length,
            itemKindBuilder: (i) => kinds[i],
            itemExtentBuilder: (i) => kinds[i].isItem ? height : 30,
            itemBuilder: (_, i) => Text('$i'),
          ),
        ]),
      );
      final render = t.renderObject<RenderMzSliver>(find.byType(MzSliver));
      double end() => 200 - render.activeTrailingExtent;
      // From where the second header is about to enter, the total covers it.
      final entry = 30 + 12 * height - 200;
      for (final from in [0.0, entry]) {
        controller.jumpTo(from);
        await t.pump();
        expect(end(), 170);
        key.currentState!.revealIndex(item).ignore();
        await t.pump();
        expect(_shown(t, 200)[item]!.bottom, lessThanOrEqualTo(end()));
        expect(controller.offset, moreOrLessEquals(entry, epsilon: 0.6));
      }
    });
  }

  testWidgets('a row and the footer below it land right above the total', (
    t,
  ) async {
    final key = GlobalKey<MzSliverState>();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await t.pumpWidget(
      testHost(controller: controller, width: 300, height: 200, [
        MzSliver.builder(
          key: key,
          itemCount: 21,
          itemKindBuilder: (i) => switch (i) {
            0 => const .header(level: 0),
            1 => const .header(level: 1),
            10 => const .footer(level: 1),
            20 => const .footer(level: 0),
            _ => MzSliverItemKind.item,
          },
          itemExtentBuilder: (_) => 30,
          itemBuilder: (_, i) => Text('$i'),
        ),
      ]),
    );
    for (final alignment in [null, 1.0]) {
      controller.jumpTo(0);
      await t.pump();
      key.currentState!.revealIndex(9, alignment: alignment).ignore();
      await t.pump();
      expect(controller.offset, 11 * 30 - 170, reason: 'alignment $alignment');
      expect(_shown(t, 200)[9]!.bottom, 140);
      expect(_shown(t, 200)[10]!.bottom, 170);
    }
  });

  testWidgets(
    'a footer a hair past the pin of the total goes back to its own',
    (t) async {
      final key = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await t.pumpWidget(
        testHost(controller: controller, width: 300, height: 200, [
          MzSliver.builder(
            key: key,
            itemCount: 15,
            itemKindBuilder: (i) => switch (i) {
              0 => const .header(level: 0),
              13 || 14 => const .footer(level: 0),
              _ => MzSliverItemKind.item,
            },
            itemExtentBuilder: (_) => 40,
            itemBuilder: (_, i) => Text('$i'),
          ),
        ]),
      );
      const place = 14 * 40.0 - 200;
      controller.jumpTo(place + 0.25);
      await t.pump();
      expect(_shown(t, 200)[14]!.top, lessThan(_shown(t, 200)[13]!.bottom));
      key.currentState!.revealIndex(13).ignore();
      await t.pump();
      expect(controller.offset, place);
      expect(_shown(t, 200)[13]!.bottom, 200);
    },
  );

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
      if (random.nextBool()) kinds.add(const .footer(level: 0));
      final lastSection = kinds.lastIndexOf(const .header(level: 0));
      // Rows lower than a footer can lie whole behind one.
      final tallest = random.nextBool() ? 120 : 10;
      final extents = [
        for (final kind in kinds)
          10.0 + random.nextInt(kind.isItem ? tallest : 30),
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
        // Right above the last section its footer takes the total's place.
        final isAbove = random.nextInt(4) == 0;
        final item = isAbove
            ? lastSection - 1 - random.nextInt(3)
            : random.nextInt(kinds.length);
        final alignment = isAbove
            ? 1.0
            : const [null, null, 0.0, 1.0][random.nextInt(4)];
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
          final below = [
            for (final MapEntry(key: i, value: rect) in shown.entries)
              if (rect.top > row.bottom - 0.6 &&
                  rect.top < end - 0.6 &&
                  !kinds[i].isFooter)
                i,
          ];
          if (below.isNotEmpty) {
            // Only where a footer let go all at once: a pixel before, it covers
            // the item.
            final offset = controller.offset;
            controller.jumpTo(offset - 1);
            await t.pump();
            expect(
              _shown(t, height)[item]!.bottom,
              greaterThan(height - render.activeTrailingExtent + 0.6),
              reason: 'only footers below, not $below, $where',
            );
            controller.jumpTo(offset);
            await t.pump();
          }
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
