import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

import 'support/org_chart.dart';

/// A large chart and a small one that show the same place.
void main() {
  for (final smallFirst in [true, false]) {
    final order = smallFirst ? 'above' : 'below';

    Future<MzHierarchyController> pump(WidgetTester tester) async {
      final controller = MzHierarchyController();
      addTearDown(controller.dispose);
      Widget chart(String name) => MzHierarchyView<Person>(
        key: ValueKey<String>(name),
        items: org(40),
        keyOf: (p) => p.id,
        parentKeyOf: (p) => p.boss,
        nodeBuilder: (_, p, _) => Text('$name ${p.id}'),
        controller: controller,
      );
      final small = SizedBox(width: 60, height: 60, child: chart('small'));
      final large = Expanded(child: chart('large'));
      await tester.pumpWidget(
        host(
          (_) => Column(children: smallFirst ? [small, large] : [large, small]),
        ),
      );
      await tester.pumpAndSettle();
      controller.setTransform(zoomScale: 1.8);
      await controller.centerOn('c20', duration: Duration.zero);
      await tester.pumpAndSettle();
      return controller;
    }

    testWidgets('a small chart $order leaves no card of the large one out', (
      tester,
    ) async {
      final controller = await pump(tester);
      controller.zoomBySmooth(0.3, const Offset(400, 270));
      await tester.pumpAndSettle();
      final view =
          Offset.zero &
          tester.getSize(find.byKey(const ValueKey<String>('large')));
      expect([
        for (final p in org(40))
          if (view.contains(positionOf(controller, p.id)) &&
              find.text('large ${p.id}').evaluate().isEmpty)
            p.id,
      ], isEmpty);
    });

    testWidgets('with a small chart $order the first one leads the camera', (
      tester,
    ) async {
      final controller = await pump(tester);
      final first = tester.getSize(
        find.byKey(ValueKey<String>(smallFirst ? 'small' : 'large')),
      );
      expect(controller.viewportSize, first);
      expect(
        positionOf(controller, 'c20'),
        within<Offset>(distance: 1, from: first.center(Offset.zero)),
      );
    });
  }

  /// Zooms two charts out until cards are left to mount, has [leaving] go and
  /// returns the cards in view that the other one does not show in the end.
  Future<List<String>> missingAfter(
    WidgetTester tester, {
    required Set<String> leaving,
    required bool isMoving,
  }) async {
    final controller = MzHierarchyController();
    addTearDown(controller.dispose);
    final shown = {'first', 'second'};
    // The same widget each time, so that a chart is not laid out only because
    // the other one left.
    final charts = {
      for (final name in shown)
        name: MzHierarchyView<Person>(
          key: ValueKey(name),
          items: org(60),
          keyOf: (p) => p.id,
          parentKeyOf: (p) => p.boss,
          nodeBuilder: (_, p, _) => Text('$name ${p.id}'),
          controller: controller,
          minScale: 0.4,
        ),
    };
    final rebuild = await pumpChart(
      tester,
      () => Column(
        children: [
          for (final MapEntry(key: name, value: chart) in charts.entries)
            SizedBox(
              height: name == 'first' ? 200 : 300,
              child: shown.contains(name) ? chart : null,
            ),
        ],
      ),
    );
    controller.setTransform(zoomScale: 1.8);
    await controller.centerOn('c20', duration: Duration.zero);
    await tester.pumpAndSettle();
    controller.zoomBySmooth(0.2, const Offset(400, 100));
    await tester.pump(const Duration(milliseconds: 16));
    while (!isMoving && controller.isAnimating) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(controller.isAnimating, isMoving);
    expect(controller.isDrainingMounts, !isMoving);

    rebuild(() => shown.removeAll(leaving));
    await tester.pumpAndSettle();
    return [
      for (final name in shown)
        for (final p in org(60))
          if ((Offset.zero & tester.getSize(find.byKey(ValueKey(name))))
                  .contains(positionOf(controller, p.id)) &&
              find.text('$name ${p.id}').evaluate().isEmpty)
            '$name ${p.id}',
    ];
  }

  for (final isMoving in [true, false]) {
    final time = isMoving ? 'the camera moves' : 'cards are left to mount';

    for (final leaving in ['first', 'second']) {
      testWidgets('the other chart is whole when the $leaving leaves while '
          '$time', (tester) async {
        expect(
          await missingAfter(tester, leaving: {leaving}, isMoving: isMoving),
          isEmpty,
        );
      });
    }

    testWidgets('both charts can leave at once while $time', (tester) async {
      await missingAfter(
        tester,
        leaving: {'first', 'second'},
        isMoving: isMoving,
      );
      expect(tester.takeException(), isNull);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }
}
