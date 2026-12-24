import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

import 'support/fuzz_seeds.dart';
import 'support/org_chart.dart';

const _teams = 40;

Future<MzHierarchyController> _pump(WidgetTester tester) async {
  final controller = MzHierarchyController();
  addTearDown(controller.dispose);
  await pumpChart(
    tester,
    () => MzHierarchyView<Person>(
      items: org(_teams),
      keyOf: (p) => p.id,
      parentKeyOf: (p) => p.boss,
      nodeBuilder: personCard,
      controller: controller,
      minScale: 0.5,
    ),
  );
  controller.setTransform(zoomScale: 1.8);
  await controller.centerOn('c20', duration: Duration.zero);
  await tester.pumpAndSettle();
  return controller;
}

/// The people in view whose card is not there.
List<String> _missing(WidgetTester tester, MzHierarchyController controller) {
  final view =
      Offset.zero & tester.getSize(find.byType(MzHierarchyView<Person>));
  return [
    for (final p in org(_teams))
      if (view.contains(positionOf(controller, p.id)) &&
          find.text(p.id).evaluate().isEmpty)
        p.id,
  ];
}

/// Two fingers around the middle of the view, apart by what they are moved to.
final class _Pinch {
  _Pinch(this.tester);

  static const _middle = Offset(400, 300);

  final WidgetTester tester;
  late final TestGesture _left;
  late final TestGesture _right;

  Future<void> start(double apart) async {
    _left = await tester.startGesture(_middle - Offset(apart / 2, 0));
    _right = await tester.startGesture(_middle + Offset(apart / 2, 0));
  }

  Future<void> moveTo(double apart, [Offset by = Offset.zero]) async {
    await _left.moveTo(_middle + by - Offset(apart / 2, 0));
    await _right.moveTo(_middle + by + Offset(apart / 2, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }

  Future<void> rest() => tester
      .pump(const Duration(milliseconds: 16))
      .then((_) => tester.pumpAndSettle(const Duration(milliseconds: 16)));

  Future<void> end() async {
    await _left.up();
    await _right.up();
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('a pinch that rests shows every card in view', (tester) async {
    final controller = await _pump(tester);
    final pinch = _Pinch(tester);
    await pinch.start(400);
    for (var apart = 390.0; apart >= 160; apart -= 20) {
      await pinch.moveTo(apart);
    }
    await pinch.rest();
    expect(controller.zoomScale, inExclusiveRange(0.5, 1.2));
    expect(_missing(tester, controller), isEmpty);
    await pinch.end();
  });

  testWidgets('a pinch past the smallest scale shows every card in view', (
    tester,
  ) async {
    final controller = await _pump(tester);
    final pinch = _Pinch(tester);
    await pinch.start(700);
    await pinch.moveTo(120);
    await pinch.moveTo(110);
    await pinch.moveTo(100);
    expect(controller.zoomScale, 0.5);
    await pinch.rest();
    expect(_missing(tester, controller), isEmpty);
    await pinch.end();
  });

  testWidgets('a wheel turned on at the smallest scale leaves no card out', (
    tester,
  ) async {
    final controller = await _pump(tester);
    controller.zoomBySmooth(0.01, const Offset(400, 300));
    while (controller.isAnimating) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    controller.zoomBySmooth(0.5, const Offset(400, 300));
    await tester.pumpAndSettle();
    expect(controller.zoomScale, 0.5);
    expect(_missing(tester, controller), isEmpty);
  });

  testWidgets('random pinches show every card in view when they rest', (
    tester,
  ) async {
    for (final seed in fuzzSeeds(20)) {
      final random = math.Random(seed);
      final controller = await _pump(tester);
      final pinch = _Pinch(tester);
      await pinch.start(300);
      for (var step = 0; step < 30; step++) {
        await pinch.moveTo(
          100 + random.nextDouble() * 500,
          Offset(random.nextDouble() * 400 - 200, 0),
        );
        if (random.nextInt(4) > 0) continue;
        await pinch.rest();
        expect(
          _missing(tester, controller),
          isEmpty,
          reason: 'seed $seed, step $step, scale ${controller.zoomScale}',
        );
      }
      await pinch.end();
      await tester.pumpWidget(const SizedBox());
    }
  });
}
