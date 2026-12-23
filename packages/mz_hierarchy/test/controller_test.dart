import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

void main() {
  group('MzHierarchyController', () {
    test('worldToViewport and viewportToWorld are exact inverses', () {
      final controller = MzHierarchyController(
        panOffset: const Offset(120, -45),
        zoomScale: 1.5,
      );
      addTearDown(controller.dispose);

      const world = Offset(340, 210);
      final screen = controller.worldToViewport(world);
      expect(screen, const Offset(340 * 1.5 + 120, 210 * 1.5 - 45));
      final roundTrip = controller.viewportToWorld(screen);
      expect(roundTrip.dx, closeTo(world.dx, 1e-9));
      expect(roundTrip.dy, closeTo(world.dy, 1e-9));
    });

    test('zoomAt preserves the exact world point under the focal cursor', () {
      final controller = MzHierarchyController(panOffset: const Offset(80, 40));
      addTearDown(controller.dispose);

      const focal = Offset(300, 220);
      final worldBefore = controller.viewportToWorld(focal);
      controller.zoomAt(1.8, focal);
      final worldAfter = controller.viewportToWorld(focal);

      expect(controller.zoomScale, closeTo(1.8, 1e-9));
      expect(worldAfter.dx, closeTo(worldBefore.dx, 1e-9));
      expect(worldAfter.dy, closeTo(worldBefore.dy, 1e-9));
    });

    test('clamps zoomScale and ignores NaN/Infinity/non-positive values', () {
      final controller = MzHierarchyController();
      addTearDown(controller.dispose);

      controller.setTransform(zoomScale: 99);
      expect(controller.zoomScale, controller.maxScale);

      controller.setTransform(zoomScale: 0.001);
      expect(controller.zoomScale, controller.minScale);

      final beforePan = controller.panOffset;
      final beforeScale = controller.zoomScale;
      controller
        ..setTransform(panOffset: const Offset(double.nan, 10))
        ..setTransform(zoomScale: double.infinity)
        ..setTransform(zoomScale: -2)
        ..panBy(const Offset(double.infinity, 0))
        ..zoomAt(double.nan, const Offset(10, 10))
        ..zoomAt(1.5, const Offset(double.nan, 10));

      expect(controller.panOffset, beforePan);
      expect(controller.zoomScale, beforeScale);
    });

    testWidgets('fitToScreen, centerOn, zoomTo, and resetView '
        'animate cleanly', (tester) async {
      final controller = MzHierarchyController();
      addTearDown(controller.dispose);

      final items = <(String, String?)>[
        ('root', null),
        for (var i = 0; i < 10; i++) ('c$i', 'root'),
      ];

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 800,
            height: 600,
            child: MzHierarchyView<(String, String?)>(
              items: items,
              controller: controller,
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              nodeBuilder: (ctx, e, info) => Text(e.$1),
            ),
          ),
        ),
      );

      expect(controller.isAttached, isTrue);
      expect(controller.viewportSize, const Size(800, 600));
      expect(controller.contentBounds.width, greaterThan(1000));

      // Animated fitToScreen shrinks scale so content fits inside 800x600.
      final fitFuture = controller.fitToScreen(
        duration: const Duration(milliseconds: 120),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();
      await fitFuture;

      expect(controller.zoomScale, lessThan(1.0));
      final bounds = controller.contentBounds;
      final tl = controller.worldToViewport(bounds.topLeft);
      final br = controller.worldToViewport(bounds.bottomRight);
      expect(tl.dx, greaterThanOrEqualTo(30));
      expect(br.dx, lessThanOrEqualTo(770));

      // Animated centerOn centers target node at viewport midpoint (400, 300).
      final centerFuture = controller.centerOn(
        'c5',
        targetScale: 1,
        duration: const Duration(milliseconds: 100),
      );
      await tester.pumpAndSettle();
      await centerFuture;
      final c5World = controller.nodeRectOf('c5')!.center;
      final c5Screen = controller.worldToViewport(c5World);
      expect(c5Screen.dx, closeTo(400, 1.0));
      expect(c5Screen.dy, closeTo(300, 1.0));

      // zoomTo and resetView.
      await controller.zoomTo(1.5, duration: Duration.zero);
      expect(controller.zoomScale, closeTo(1.5, 1e-6));

      await controller.resetView(duration: Duration.zero);
      expect(controller.zoomScale, closeTo(1.0, 1e-6));
    });

    testWidgets('disposing controller mid-animation completes future cleanly', (
      tester,
    ) async {
      final controller = MzHierarchyController();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 600,
            height: 400,
            child: MzHierarchyView<(String, String?)>(
              items: const <(String, String?)>[('a', null), ('b', 'a')],
              controller: controller,
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              nodeBuilder: (ctx, e, info) => Text(e.$1),
            ),
          ),
        ),
      );

      final future = controller.zoomTo(
        2,
        duration: const Duration(milliseconds: 300),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Unmount widget and dispose controller while ticker is running.
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await future;

      // Subsequent calls after dispose are safe no-ops.
      controller
        ..panBy(const Offset(10, 10))
        ..zoomAt(1.5, Offset.zero);
    });

    testWidgets(
      'clamping out-of-range initial zoomScale during mount does not throw '
      'with sibling ListenableBuilder',
      (tester) async {
        final controller = MzHierarchyController(zoomScale: 10);
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
              children: <Widget>[
                ListenableBuilder(
                  listenable: controller,
                  builder: (ctx, _) => Text('z=${controller.zoomScale}'),
                ),
                Expanded(
                  child: MzHierarchyView<(String, String?)>(
                    items: const <(String, String?)>[('a', null)],
                    controller: controller,
                    keyOf: (e) => e.$1,
                    parentKeyOf: (e) => e.$2,
                    nodeBuilder: (ctx, e, info) => Text(e.$1),
                  ),
                ),
              ],
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(controller.zoomScale, 2.5);
      },
    );

    test(
      'panAndZoomAt applies pan and focal zoom in a single notification',
      () {
        final controller = MzHierarchyController(
          panOffset: const Offset(40, 20),
        );
        addTearDown(controller.dispose);

        var notifications = 0;
        controller.addListener(() => notifications++);

        const focal = Offset(320, 240);
        const panDelta = Offset(30, -15);
        final worldAtTargetFocal = controller.viewportToWorld(focal - panDelta);

        controller.panAndZoomAt(
          panDelta: panDelta,
          targetScale: 1.6,
          focalViewportPoint: focal,
        );

        expect(notifications, 1);
        expect(controller.zoomScale, closeTo(1.6, 1e-9));
        final worldAfter = controller.viewportToWorld(focal);
        expect(worldAfter.dx, closeTo(worldAtTargetFocal.dx, 1e-6));
        expect(worldAfter.dy, closeTo(worldAtTargetFocal.dy, 1e-6));
      },
    );

    testWidgets(
      'zoomBySmooth compounds impulses, preserves focal point, and settles '
      'smoothly without leaks',
      (tester) async {
        final controller = MzHierarchyController(
          panOffset: const Offset(100, 80),
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 800,
              height: 600,
              child: MzHierarchyView<(String, String?)>(
                items: const <(String, String?)>[('a', null), ('b', 'a')],
                controller: controller,
                keyOf: (e) => e.$1,
                parentKeyOf: (e) => e.$2,
                nodeBuilder: (ctx, e, info) => Text(e.$1),
              ),
            ),
          ),
        );

        const focal = Offset(360, 250);
        final worldBefore = controller.viewportToWorld(focal);

        // Compound 3 rapid wheel detents.
        controller
          ..zoomBySmooth(1.2, focal)
          ..zoomBySmooth(1.2, focal)
          ..zoomBySmooth(1.2, focal);

        // Immediate responsive step happens synchronously (0-frame latency).
        expect(controller.zoomScale, greaterThan(1.0));
        expect(controller.targetZoomScale, closeTo(1.2 * 1.2 * 1.2, 1e-6));
        expect(controller.isAnimating, isTrue);

        // Mid-glide focal point stays locked.
        await tester.pump(const Duration(milliseconds: 24));
        final worldMid = controller.viewportToWorld(focal);
        expect(worldMid.dx, closeTo(worldBefore.dx, 0.5));
        expect(worldMid.dy, closeTo(worldBefore.dy, 0.5));

        // Settles cleanly to exact compounded target scale.
        await tester.pumpAndSettle();
        expect(controller.isAnimating, isFalse);
        expect(controller.zoomScale, closeTo(1.2 * 1.2 * 1.2, 0.01));
        final worldAfter = controller.viewportToWorld(focal);
        expect(worldAfter.dx, closeTo(worldBefore.dx, 0.5));
        expect(worldAfter.dy, closeTo(worldBefore.dy, 0.5));
      },
    );

    testWidgets(
      'zoomTo interpolates scale logarithmically and keeps focal point locked',
      (tester) async {
        final controller = MzHierarchyController(
          panOffset: const Offset(120, 90),
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 800,
              height: 600,
              child: MzHierarchyView<(String, String?)>(
                items: const <(String, String?)>[('a', null), ('b', 'a')],
                controller: controller,
                keyOf: (e) => e.$1,
                parentKeyOf: (e) => e.$2,
                nodeBuilder: (ctx, e, info) => Text(e.$1),
              ),
            ),
          ),
        );

        const focal = Offset(400, 300);
        final worldBefore = controller.viewportToWorld(focal);

        final future = controller.zoomTo(
          0.25,
          focalViewportPoint: focal,
          curve: Curves.linear,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Geometric midpoint between 1.0 and 0.25 is sqrt(0.25) = 0.5 (not
        // arithmetic 0.625!), and focal point must stay dead-locked.
        expect(controller.zoomScale, closeTo(0.5, 0.02));
        final worldMid = controller.viewportToWorld(focal);
        expect(worldMid.dx, closeTo(worldBefore.dx, 0.5));
        expect(worldMid.dy, closeTo(worldBefore.dy, 0.5));

        await tester.pumpAndSettle();
        await future;
        expect(controller.zoomScale, closeTo(0.25, 1e-6));
      },
    );
  });
}
