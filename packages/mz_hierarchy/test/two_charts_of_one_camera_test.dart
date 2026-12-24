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
}
