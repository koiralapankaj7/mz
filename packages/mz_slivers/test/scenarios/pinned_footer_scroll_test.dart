// A pinned footer moves with the scroll. In a small view it steps aside for a
// header that pins in its section, with the deeper footers that pin above it,
// and for nothing else: a header that slides out for the next one makes no
// room.
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

typedef _Item = ({MzSliverItemKind kind, double height});

void main() {
  Future<RenderMzSliver> pump(
    WidgetTester tester,
    ScrollController controller,
    double height,
    List<_Item> items,
  ) async {
    await tester.pumpWidget(
      testHost(
        [
          MzSliver.builder(
            itemCount: items.length,
            itemKindBuilder: (i) => items[i].kind,
            itemExtentBuilder: (i) => items[i].height,
            itemBuilder: (_, i) => const SizedBox(),
          ),
        ],
        controller: controller,
        width: 300,
        height: height,
      ),
    );
    return tester.renderObject(find.byType(MzSliver));
  }

  testWidgets('a footer without room pins at no offset', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    // Headers and footers of 40 in 80.
    final render = await pump(tester, controller, 80, [
      for (var section = 0; section < 3; section++) ...[
        (kind: const .header(level: 0), height: 40),
        for (var i = 0; i < 5; i++) (kind: MzSliverItemKind.item, height: 40),
        (kind: const .footer(level: 0), height: 40),
      ],
    ]);
    for (var offset = 0.0; offset <= 700; offset += 5) {
      controller.jumpTo(offset);
      await tester.pump();
      expect(render.pinnedFooters, isEmpty, reason: '$offset');
    }
  });

  testWidgets(
    'no header jumps, and no footer but for a header in its section',
    (tester) async {
      for (final seed in fuzzSeeds(16)) {
        final random = Random(seed);
        final height = 60.0 + random.nextInt(240);
        _Item item(MzSliverItemKind kind, int least) =>
            (kind: kind, height: least + random.nextInt(50).toDouble());
        List<_Item> rows(int most) => [
          for (var i = random.nextInt(most); i > 0; i--)
            item(MzSliverItemKind.item, 10),
        ];
        final items = [
          for (var section = 0; section < 5; section++) ...[
            item(const .header(level: 0), 15),
            for (var inner = random.nextInt(3); inner > 0; inner--) ...[
              item(const .header(level: 1), 15),
              ...rows(6),
              if (random.nextBool()) item(const .footer(level: 1), 15),
            ],
            ...rows(8),
            if (random.nextInt(4) > 0) item(const .footer(level: 0), 15),
          ],
        ];
        final controller = ScrollController();
        final render = await pump(tester, controller, height, items);
        Map<int, double> places() => {
          for (final MapEntry(key: i, value: child)
              in render.itemChildren.entries)
            if (!items[i].kind.isItem)
              i:
                  (child.parentData! as MzSliverParentData).mainAxisOffset -
                  controller.offset,
        };
        Set<int> pinnedIn(int footer) => {
          for (final h in render.pinnedHeaders)
            if (h < footer &&
                h >
                    items.lastIndexWhere(
                      (item) =>
                          item.kind.isHeader &&
                          item.kind.level == items[footer].kind.level,
                      footer,
                    ))
              h,
        };
        List<int> enclosingFooters(int footer) {
          final result = <int>[];
          var level = items[footer].kind.level!;
          for (var i = footer + 1; i < items.length && level > 0; i++) {
            final kind = items[i].kind;
            final next = kind.level;
            if (next == null || next >= level) continue;
            if (kind.isFooter) result.add(i);
            level = next;
          }
          return result;
        }

        Map<int, Set<int>> nested() => {
          for (var f = 0; f < items.length; f++)
            if (items[f].kind.isFooter) f: pinnedIn(f),
        };
        var before = places();
        var inside = nested();
        var pinnedBefore = render.pinnedFooters.toSet();
        while (controller.offset + 1 < controller.position.maxScrollExtent) {
          controller.jumpTo(controller.offset + 1);
          await tester.pump();
          final after = places();
          final pinnedAfter = render.pinnedFooters.toSet();
          for (final MapEntry(key: i, value: y) in after.entries) {
            // What the other pins leave of the view.
            final top = [
              0.0,
              for (final h in render.pinnedHeaders)
                if (h != i) after[h]! + items[h].height,
            ].reduce(max);
            final bottom = [
              height,
              for (final f in render.pinnedFooters)
                if (f != i) after[f]!,
            ].reduce(min);
            bool shows(double y) =>
                y < bottom - 1.01 && y + items[i].height > top + 1.01;
            final was = before[i];
            if (was == null || !shows(was) && !shows(y)) continue;
            if (inside[i] case final pinned?
                when !setEquals(pinned, pinnedIn(i))) {
              continue;
            }
            if (items[i].kind.isFooter &&
                enclosingFooters(i).any(
                  (outer) =>
                      pinnedBefore.contains(outer) !=
                          pinnedAfter.contains(outer) &&
                      !setEquals(inside[outer], pinnedIn(outer)),
                )) {
              continue;
            }
            expect(
              y,
              closeTo(was, 1.01),
              reason:
                  'seed $seed, ${items[i].kind} $i at offset '
                  '${controller.offset} of a view of $height',
            );
          }
          before = after;
          inside = nested();
          pinnedBefore = pinnedAfter;
        }
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
    },
  );
}
