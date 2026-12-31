// The end of a list comes up as rows measure shorter than estimated. A jump,
// a drag or a fling that moves the view past the new end in that frame shows
// the last rows at once: the scroll physics keep a position that moved where it
// is, and the view would be blank while it springs back.
@TestOn('vm')
library;

import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

const _view = 600.0;

/// Where a list lies in its scroll view.
enum _Place { plain, reversed, beforeCenter }

Widget _host(ScrollController controller, _Place place, Widget list) {
  const center = ValueKey('center');
  return testHost(
    controller: controller,
    reverse: place == .reversed,
    center: place == .beforeCenter ? center : null,
    [
      list,
      if (place == .beforeCenter)
        const SliverToBoxAdapter(
          key: center,
          child: SizedBox(height: _view),
        ),
    ],
  );
}

/// The scroll offsets from the list's start to its end.
(double, double) _range(ScrollPosition position, _Place place) =>
    place == .beforeCenter
    ? (-_view, position.minScrollExtent)
    : (0, position.maxScrollExtent);

/// How many rows of the list reach into the view.
int _shown(WidgetTester t) => _renderOf(t).itemChildren.values.where((row) {
  if (!row.hasSize) return false;
  final top = row.localToGlobal(.zero).dy;
  return top < _view - 0.01 && top + row.size.height > 0.01;
}).length;

RenderMzSliver _renderOf(WidgetTester t) =>
    t.renderObject<RenderMzSliver>(find.byType(MzSliver, skipOffstage: false));

void main() {
  for (final place in _Place.values) {
    testWidgets('a jump past the end the rows measured there make, $place', (
      t,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await t.pumpWidget(
        _host(
          controller,
          place,
          MzSliver.builder(
            itemCount: 1200,
            itemBuilder: (_, i) => SizedBox(height: i < 40 ? 400 : 8),
          ),
        ),
      );
      final position = controller.position;
      final (start, end) = _range(position, place);
      position.jumpTo(start + (end - start) * 0.98);
      await t.pump();
      expect(_shown(t), greaterThan(0));
      expect(
        position.pixels,
        inInclusiveRange(position.minScrollExtent, position.maxScrollExtent),
      );
    });
  }

  testWidgets('a jump into tiles the ones below them made too high', (t) async {
    // The tiles above the view take what those measured below them are
    // shorter, so the list ends far above its extent once they measure.
    for (final reversed in [false, true]) {
      final controller = ScrollController();
      await t.pumpWidget(
        _host(
          controller,
          reversed ? .reversed : .plain,
          MzSliver.builder(
            itemCount: 1200,
            layout: MzMasonryLayout.count(crossAxisCount: 1),
            itemBuilder: (_, i) => SizedBox(height: i < 40 ? 400 : 8),
          ),
        ),
      );
      final position = controller.position
        ..jumpTo(controller.position.maxScrollExtent);
      await t.pump();
      for (var i = 0; i < 30; i++) {
        position.jumpTo(position.pixels - 100);
        await t.pump();
      }
      final extent = position.maxScrollExtent;
      position.jumpTo(position.pixels - _view - 2 * 250 - 200);
      await t.pump();
      expect(position.maxScrollExtent, lessThan(extent));
      expect(position.pixels, lessThanOrEqualTo(position.maxScrollExtent));
      expect(_shown(t), greaterThan(0));
      await t.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });

  testWidgets('jumps, drags and flings always show rows', (t) async {
    for (final seed in fuzzSeeds(60)) {
      final random = Random(seed);
      final place = _Place.values[random.nextInt(3)];
      final layout = switch (random.nextInt(3)) {
        0 => const MzListLayout(),
        1 => MzMasonryLayout.count(crossAxisCount: 1 + random.nextInt(3)),
        _ => MzGridLayout.count(crossAxisCount: 3, mainAxisExtent: 70),
      };
      final pins = random.nextBool();
      final turn = random.nextInt(60);
      final (near, far) = random.nextInt(4) > 0 ? (400, 8) : (20, 300);
      final count = 200 + random.nextInt(1500);
      final extents = [
        for (var i = 0; i < count; i++)
          (i < turn ? near : far) + random.nextInt(9).toDouble(),
      ];
      final controller = ScrollController();
      await t.pumpWidget(
        _host(
          controller,
          place,
          MzSliver.builder(
            itemCount: extents.length,
            layout: layout,
            itemKindBuilder: !pins
                ? null
                : (i) => switch (i % 30) {
                    0 => const .header(level: 0),
                    29 => const .footer(level: 0),
                    _ => .item,
                  },
            itemBuilder: (_, i) => SizedBox(height: extents[i]),
          ),
        ),
      );
      final position = controller.position;
      void check(String step) {
        final reason = 'seed $seed, $place, $layout, pins $pins, $step';
        expect(t.takeException(), isNull, reason: reason);
        // The view may show the rows after the list only.
        if (place != .beforeCenter || position.pixels <= -_view) {
          expect(_shown(t), greaterThan(0), reason: reason);
        }
        // These physics keep the user in the range, so the list has to as well.
        expect(position.outOfRange, isFalse, reason: '$reason, $position');
      }

      for (var step = 0; step < 8; step++) {
        switch (random.nextInt(3)) {
          case 0:
            final (start, end) = _range(position, place);
            position.jumpTo(
              random.nextBool()
                  ? start + (end - start) * random.nextDouble()
                  : (position.pixels + _view * (random.nextInt(17) - 8)).clamp(
                      position.minScrollExtent,
                      position.maxScrollExtent,
                    ),
            );
            await t.pump();
            check('step $step: a jump');
          case 1:
            final finger = await t.startGesture(const Offset(400, 300));
            final sign = random.nextBool() ? 1 : -1;
            for (var i = 0; i < 6; i++) {
              await finger.moveBy(
                Offset(0, sign * (10 + random.nextInt(90)).toDouble()),
              );
              await t.pump(const Duration(milliseconds: 16));
              check('step $step: a drag');
            }
            await finger.up();
            await t.pump();
          default:
            await t.fling(
              find.byType(CustomScrollView),
              Offset(0, random.nextBool() ? -300 : 300),
              1000 + random.nextInt(9000).toDouble(),
            );
            for (var i = 0; i < 12; i++) {
              await t.pump(const Duration(milliseconds: 100));
              check('step $step: a fling');
            }
            await t.pumpAndSettle();
        }
      }
      await t.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });
}
