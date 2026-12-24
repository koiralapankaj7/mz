import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

import 'support/org_chart.dart';

const Offset _center = Offset(400, 300);

/// Whoever waits until the camera rests hears of it however a movement ends.
void main() {
  late MzHierarchyController controller;
  late List<(Offset, double, bool)> told;

  (Offset, double, bool) state() =>
      (controller.panOffset, controller.zoomScale, controller.isInteracting);

  setUp(() {
    controller = MzHierarchyController();
    addTearDown(controller.dispose);
    told = <(Offset, double, bool)>[];
    controller.addListener(() => told.add(state()));
  });

  Widget chart({bool movable = true, Key? key}) => MzHierarchyView<Person>(
    key: key,
    items: org(6),
    keyOf: (p) => p.id,
    parentKeyOf: (p) => p.boss,
    controller: controller,
    panEnabled: movable,
    zoomEnabled: movable,
    nodeBuilder: personCard,
  );

  void fly() => controller.centerOn('c5').ignore();
  void wheel() => controller.panByInteractive(const Offset(5, 0));
  void smoothZoom() => controller.zoomBySmooth(.8, _center);

  final movements = <String, VoidCallback>{
    'a flight': fly,
    'a wheel': wheel,
    'a smooth zoom': smoothZoom,
    'a wheel and a smooth zoom': () {
      wheel();
      smoothZoom();
    },
  };
  final ends = <String, VoidCallback>{
    'by itself': () {},
    'with setTransform to where it is': () =>
        controller.setTransform(panOffset: controller.panOffset),
    'with zoomAt to the zoom it has': () =>
        controller.zoomAt(controller.zoomScale, _center),
    'with panAndZoomAt to where it is': () => controller.panAndZoomAt(
      targetScale: controller.zoomScale,
      focalViewportPoint: _center,
    ),
    'with panBy': () => controller.panBy(const Offset(3, 0)),
    'with zoomTo to the zoom it has': () => controller
        .zoomTo(controller.zoomScale, duration: Duration.zero)
        .ignore(),
    'with resetView': () => controller.resetView().ignore(),
    'with a wheel': wheel,
    'with a smooth zoom': smoothZoom,
  };

  movements.forEach((movement, start) {
    ends.forEach((name, end) {
      testWidgets('$movement ends $name', (tester) async {
        await pumpChart(tester, chart);
        told.clear();

        start();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        expect(controller.isInteracting, isTrue);
        end();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();

        expect(controller.isInteracting, isFalse);
        expect(told.last, state(), reason: 'the last state is told');
        for (var i = 1; i < told.length; i++) {
          expect(told[i], isNot(told[i - 1]), reason: 'state $i is told twice');
        }
      });
    });
  });

  testWidgets('a zoom past the limit ends a flight', (tester) async {
    await pumpChart(tester, chart);
    controller.setTransform(zoomScale: controller.maxScale);
    await tester.pumpAndSettle();
    fly();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    told.clear();

    controller.zoomBySmooth(2, _center);
    expect(told, <Object>[state()]);
    expect(controller.isInteracting, isFalse);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a drag ends when the chart is made immovable', (tester) async {
    var movable = true;
    final change = await pumpChart(tester, () => chart(movable: movable));
    final drag = await tester.startGesture(_center);
    await drag.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(controller.isInteracting, isTrue);

    change(() => movable = false);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.isInteracting, isFalse);
    expect(told.last, state());
    await drag.up();
  });

  for (final closing in <String>['a', 'b']) {
    testWidgets('a movement ends when chart $closing of two closes', (
      tester,
    ) async {
      final shown = <String>{'a', 'b'};
      final change = await pumpChart(
        tester,
        () => Stack(
          children: <Widget>[
            for (final id in shown)
              Positioned.fill(key: ValueKey<String>(id), child: chart()),
          ],
        ),
      );
      final drag = await tester.startGesture(_center);
      await drag.moveBy(const Offset(40, 0));
      await tester.pump();
      fly();
      await tester.pump(const Duration(milliseconds: 40));

      change(() => shown.remove(closing));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(controller.isInteracting, isFalse);
      expect(told.last, state());
      expect(tester.takeException(), isNull);
      await drag.up();
    });
  }

  testWidgets('a flight that something ends early arrives', (tester) async {
    await pumpChart(tester, chart);
    var arrived = false;
    unawaited(controller.centerOn('c5').then((_) => arrived = true));
    await tester.pump(const Duration(milliseconds: 40));
    controller.setTransform(panOffset: controller.panOffset);
    await tester.pump();
    expect(arrived, isTrue);
  });
}
