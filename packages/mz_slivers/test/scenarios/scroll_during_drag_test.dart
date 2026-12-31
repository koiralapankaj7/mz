// The view may scroll while an item is dragged: the items that come into it
// make room for the gap like the ones that were there.
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

const _pickup = Duration(milliseconds: 550);

void main() {
  Future<void> pumpItems(
    WidgetTester tester,
    ScrollController controller,
    List<double> heights, {
    MzSliverLayout layout = const MzListLayout(),
    bool measured = false,
    GlobalKey<MzSliverState>? state,
  }) => tester.pumpWidget(
    testHost(
      [
        MzSliver.builder(
          key: state,
          itemCount: heights.length,
          layout: layout,
          itemExtentBuilder: measured ? null : (i) => heights[i],
          reorder: MzReorderConfig(onReorder: (_) {}),
          itemBuilder: (_, i) =>
              SizedBox(key: ValueKey(i), height: heights[i], child: Text('$i')),
        ),
      ],
      controller: controller,
      width: 400,
      height: 600,
    ),
  );

  testWidgets('rows scrolled out and back in stay out of the gap', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpItems(tester, controller, List.filled(200, 50));
    final drag = await tester.startGesture(tester.getCenter(find.text('2')));
    await tester.pump(_pickup);
    await drag.moveBy(const Offset(0, 160));
    await tester.pumpAndSettle();
    double top(int i) => tester.getTopLeft(find.byKey(ValueKey(i))).dy;
    final before = [
      for (final i in [3, 4, 5, 6, 7]) top(i),
    ];
    expect(before, [100, 150, 250, 300, 350]);

    controller.jumpTo(3000);
    await tester.pump();
    expect(find.text('3'), findsNothing);
    controller.jumpTo(0);
    await tester.pump();

    expect([
      for (final i in [3, 4, 5, 6, 7]) top(i),
    ], before);
    await drag.up();
    await tester.pumpAndSettle();
  });

  for (final masonry in [false, true]) {
    testWidgets('every ${masonry ? 'tile' : 'row'} is where the gap puts it, '
        'however the drag and the view move', (tester) async {
      for (final seed in fuzzSeeds(30)) {
        final random = Random(seed);
        final heights = [
          for (var i = 60 + random.nextInt(200); i > 0; i--)
            40.0 + random.nextInt(120),
        ];
        final state = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        await pumpItems(
          tester,
          controller,
          heights,
          layout: masonry
              ? MzMasonryLayout.count(crossAxisCount: 1 + random.nextInt(4))
              : const MzListLayout(),
          measured: random.nextBool(),
          state: state,
        );
        final position = controller.position;
        controller.jumpTo(random.nextDouble() * position.maxScrollExtent * .8);
        await tester.pump();
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        final drag = await tester.startGesture(const Offset(50, 300));
        await tester.pump(_pickup);
        final from = state.currentState!.sourceIndex!;
        for (var step = 0; step < 4; step++) {
          if (random.nextBool()) {
            await drag.moveTo(
              Offset(20.0 + random.nextInt(360), 100.0 + random.nextInt(400)),
            );
          }
          controller.jumpTo(
            (controller.offset + random.nextInt(2400) - 1200).clamp(
              0,
              position.maxScrollExtent,
            ),
          );
          await tester.pumpAndSettle();
          final insert = state.currentState!.insertIndex!;
          final shown = render.itemChildren.keys.toList()..sort();
          final shifts = render.reorderPaint!.reflowShifts(from, insert, shown);
          for (final i in shown) {
            if (i == from) continue;
            final shift =
                shifts?[i] ??
                Offset(
                  0,
                  i > from && i < insert
                      ? -heights[from]
                      : i < from && i >= insert
                      ? heights[from]
                      : 0,
                );
            final place = Offset(
              render.items.crossOffsetOf(i),
              render.items.offsetAt(i) - controller.offset,
            );
            expect(
              tester.getTopLeft(find.byKey(ValueKey(i), skipOffstage: false)),
              offsetMoreOrLessEquals(place + shift, epsilon: 1e-6),
              reason:
                  'seed $seed, step $step: item $i as $from drops at gap '
                  '$insert',
            );
          }
        }
        await drag.up();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
    });
  }
}
