// While a masonry tile is dragged the other tiles show where they land: the
// preview is the layout of the reordered tiles, however far the drag moved
// and whichever way it moved before.
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

typedef _Tile = ({double height, bool header});

void main() {
  for (final headers in [false, true]) {
    testWidgets('a masonry preview${headers ? ' with headers' : ''} is the '
        'layout the drop gives', (tester) async {
      for (final seed in fuzzSeeds(6)) {
        final random = math.Random(seed);
        final columns = 1 + random.nextInt(5);
        final spacing = random.nextInt(3) * 4.0;
        final tiles = <_Tile>[
          for (var i = 0; i < 3000; i++)
            if (headers && random.nextInt(200) == 0)
              (height: 30, header: true)
            else
              (height: 40.0 + random.nextInt(120), header: false),
        ];
        Future<RenderMzSliver> mount(
          List<_Tile> tiles,
          ScrollController controller,
        ) async {
          await tester.pumpWidget(
            testHost(
              [
                MzSliver.builder(
                  key: UniqueKey(),
                  itemCount: tiles.length,
                  layout: MzMasonryLayout.count(
                    crossAxisCount: columns,
                    mainAxisSpacing: spacing,
                    crossAxisSpacing: spacing,
                  ),
                  itemKindBuilder: (i) => tiles[i].header
                      ? const MzSliverItemKind.header(level: 0, pinned: false)
                      : MzSliverItemKind.item,
                  itemExtentBuilder: (i) => tiles[i].height,
                  reorder: MzReorderConfig(onReorder: (_) {}),
                  itemBuilder: (_, i) => Text('$i'),
                ),
              ],
              controller: controller,
              width: 400,
              height: 600,
            ),
          );
          return tester.renderObject(find.byType(MzSliver));
        }

        final controller = ScrollController();
        addTearDown(controller.dispose);
        final from = tiles.indexWhere((tile) => !tile.header, 1000);
        final render = await mount(tiles, controller);
        final previews = <({int insert, Map<int, Offset> places})>[];
        // Away in steps, past far jumps, and back over the start.
        for (final distance in [3, 40, 700, 650, 1900, 1200, 90, -5, -900, 8]) {
          final insert = from + distance;
          controller.jumpTo(math.max(0, render.items.offsetAt(insert) - 300));
          await tester.pump();
          final shown = render.itemChildren.keys.toList()..sort();
          final shifts = render.reorderPaint!.reflowShifts(
            from,
            insert,
            shown,
          )!;
          previews.add((
            insert: insert,
            places: {
              for (final i in shown.followedBy([from]))
                i:
                    Offset(
                      render.items.crossOffsetOf(i),
                      render.items.offsetAt(i),
                    ) +
                    shifts[i]!,
            },
          ));
        }
        for (final (:insert, :places) in previews) {
          final dropAt = insert > from ? insert - 1 : insert;
          final order = [for (var i = 0; i < tiles.length; i++) i]
            ..removeAt(from)
            ..insert(dropAt, from);
          final dropped = (await mount([
            for (final i in order) tiles[i],
          ], controller)).items;
          for (final MapEntry(key: i, value: place) in places.entries) {
            final at = order.indexOf(i);
            expect(
              (place - Offset(dropped.crossOffsetOf(at), dropped.offsetAt(at)))
                  .distance,
              closeTo(0, 1e-6),
              reason:
                  'seed $seed, $columns columns, spacing $spacing: tile $i as '
                  '$from drops at gap $insert',
            );
          }
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
}
