// What pins follows from the heights headers and footers have now: one that
// changed its height out of the view is measured before it is left out.
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';

typedef _Item = ({MzSliverItemKind kind, double height});

const _view = 300.0;

void main() {
  /// A list of [items] that measures the headers and footers, beside one that
  /// is told their heights.
  Future<(RenderMzSliver, RenderMzSliver)> pump(
    WidgetTester tester,
    ScrollController controller,
    ScrollController told,
    List<_Item> items, {
    void Function(int item)? onBuild,
  }) async {
    MzSliver sliver({required bool declared}) => MzSliver.builder(
      key: ValueKey(declared),
      itemCount: items.length,
      itemKindBuilder: (i) => items[i].kind,
      itemExtentBuilder: (i) =>
          declared || items[i].kind.isItem ? items[i].height : null,
      itemBuilder: (_, i) {
        if (!declared) onBuild?.call(i);
        return SizedBox(height: items[i].height);
      },
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            height: _view,
            child: Row(
              children: [
                for (final declared in [false, true])
                  Expanded(
                    child: CustomScrollView(
                      controller: declared ? told : controller,
                      slivers: [sliver(declared: declared)],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return (
      tester.renderObject<RenderMzSliver>(find.byKey(const ValueKey(false))),
      tester.renderObject<RenderMzSliver>(find.byKey(const ValueKey(true))),
    );
  }

  (ScrollController, ScrollController) controllers() {
    final both = (ScrollController(), ScrollController());
    addTearDown(both.$1.dispose);
    addTearDown(both.$2.dispose);
    return both;
  }

  // Seen at a row far enough from the changed item that it is not built.
  for (final (name, changed, away, row) in [
    ('footer', 30, 0.0, 12),
    ('header', 10, 3000.0, 20),
  ]) {
    testWidgets('a $name that got small out of the view pins', (tester) async {
      final (controller, told) = controllers();
      List<_Item> items(double height) => [
        for (var i = 0; i < 100; i++)
          (
            kind: switch (i) {
              10 => const MzSliverItemKind.header(level: 0),
              30 => const MzSliverItemKind.footer(level: 0),
              _ => MzSliverItemKind.item,
            },
            height: i == changed ? height : 40,
          ),
      ];
      final (render, _) = await pump(tester, controller, told, items(500));
      controller.jumpTo(changed * 40);
      await tester.pump();
      expect(render.items.extentAt(changed), 500);
      controller.jumpTo(away);
      await tester.pump();
      await pump(tester, controller, told, items(40));

      controller.jumpTo(render.items.offsetAt(row));
      await tester.pump();
      expect(render.pinnedHeaders, [10]);
      expect(render.pinnedFooters, [30]);
    });
  }

  testWidgets('a footer too tall to pin is built once for its section', (
    tester,
  ) async {
    final (controller, told) = controllers();
    var builds = 0;
    final (render, _) = await pump(tester, controller, told, [
      (kind: const .header(level: 0), height: 40),
      for (var i = 0; i < 60; i++) (kind: MzSliverItemKind.item, height: 40),
      (kind: const .footer(level: 0), height: 400),
    ], onBuild: (i) => builds += i == 61 ? 1 : 0);
    for (var offset = 0.0; offset <= 1200; offset += 40) {
      controller.jumpTo(offset);
      await tester.pump();
      expect(render.pinnedFooters, isEmpty);
    }
    expect(builds, 1);
  });

  testWidgets('whatever changes out of the view, the pins are those of a list '
      'that knows every height', (tester) async {
    for (final seed in fuzzSeeds(25)) {
      final random = Random(seed);
      double pinHeight() => random.nextInt(4) == 0
          ? 100.0 + random.nextInt(400)
          : 20.0 + random.nextInt(60);
      final kinds = <MzSliverItemKind>[
        for (var section = 0; section < 6; section++) ...[
          const .header(level: 0),
          for (var inner = random.nextInt(3); inner > 0; inner--) ...[
            const .header(level: 1),
            for (var i = random.nextInt(9); i > 0; i--) MzSliverItemKind.item,
            if (random.nextBool()) const .footer(level: 1),
          ],
          for (var i = random.nextInt(9); i > 0; i--) MzSliverItemKind.item,
          if (random.nextInt(4) > 0) const .footer(level: 0),
        ],
      ];
      var items = <_Item>[
        for (final kind in kinds)
          (kind: kind, height: kind.isItem ? 40 : pinHeight()),
      ];
      await tester.pumpWidget(const SizedBox());
      final (controller, told) = controllers();
      for (var step = 0; step < 8; step++) {
        items = [
          for (final item in items)
            if (item.kind.isItem || random.nextInt(3) > 0)
              item
            else
              (kind: item.kind, height: pinHeight()),
        ];
        final (list, other) = await pump(tester, controller, told, items);
        controller.jumpTo(
          random.nextDouble() * controller.position.maxScrollExtent,
        );
        await tester.pump();
        // The item in the middle of the view, at the same place in both.
        final item = list.firstItemIntersecting(controller.offset + _view / 2);
        final top = list.items.offsetAt(item) - controller.offset;
        final offset = other.items.offsetAt(item) - top;
        if (offset < 0 || offset > told.position.maxScrollExtent) continue;
        told.jumpTo(offset);
        await tester.pump();
        expect(
          '${list.pinnedHeaders} ${list.pinnedFooters}',
          '${other.pinnedHeaders} ${other.pinnedFooters}',
          reason: 'seed $seed, step $step, item $item at $top',
        );
      }
    }
  });
}
