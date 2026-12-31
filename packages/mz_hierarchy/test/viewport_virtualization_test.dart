import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

class _NodeCard extends StatelessWidget {
  const _NodeCard({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(color: Color(0xFFFFFFFF)),
    child: Center(child: Text(label)),
  );
}

List<(String, String?)> _makeOrg(int count) => List<(String, String?)>.generate(
  count,
  (i) => ('n$i', i == 0 ? null : 'n${(i - 1) ~/ 5}'),
  growable: false,
);

void main() {
  group('Viewport virtualization & LOD', () {
    testWidgets('mounts only a tiny fraction of 2,500 nodes and pans without '
        'widget rebuilds', (tester) async {
      final items = _makeOrg(2500);
      final controller = MzHierarchyController();
      addTearDown(controller.dispose);

      var hostBuildCount = 0;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StatefulBuilder(
            builder: (context, setState) {
              hostBuildCount++;
              return SizedBox(
                width: 800,
                height: 600,
                child: MzHierarchyView<(String, String?)>(
                  items: items,
                  controller: controller,
                  keyOf: (e) => e.$1,
                  parentKeyOf: (e) => e.$2,
                  orientation: MzHierarchyOrientation.compact,
                  nodeBuilder: (ctx, item, info) => _NodeCard(label: item.$1),
                ),
              );
            },
          ),
        ),
      );

      expect(hostBuildCount, 1);
      expect(controller.mountedNodeCount, greaterThan(0));
      expect(
        controller.mountedNodeCount,
        lessThan(80),
        reason: 'Must virtualize 2,500 nodes down to visible + cache only',
      );
      expect(
        find.byType(_NodeCard).evaluate().length,
        controller.mountedNodeCount,
      );

      // Center on a distant leaf far off-screen: mounted nodes swap, host
      // widget never rebuilds!
      await controller.centerOn('n2400', duration: Duration.zero);
      await tester.pump();

      expect(hostBuildCount, 1);
      expect(find.text('n2400'), findsOneWidget);
      expect(find.text('n0'), findsNothing);
      expect(controller.mountedNodeCount, lessThan(80));
    });

    testWidgets('switches cleanly to canvas LOD below lodThreshold and back', (
      tester,
    ) async {
      final items = _makeOrg(300);
      final controller = MzHierarchyController();
      addTearDown(controller.dispose);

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
              lodThreshold: 0.35,
              lodColorBuilder: (item, info) => const Color(0xFF3B82F6),
              nodeBuilder: (ctx, item, info) => _NodeCard(label: item.$1),
            ),
          ),
        ),
      );

      expect(controller.isLodActive, isFalse);
      expect(controller.mountedNodeCount, greaterThan(0));

      // Zoom out below lodThreshold -> 0 Flutter node cards mounted!
      controller.setTransform(zoomScale: 0.2);
      await tester.pump();

      expect(controller.isLodActive, isTrue);
      expect(controller.mountedNodeCount, 0);
      expect(find.byType(_NodeCard), findsNothing);

      // Zoom back above lodThreshold -> node cards remount cleanly!
      controller.setTransform(zoomScale: 0.8);
      await tester.pump();

      expect(controller.isLodActive, isFalse);
      expect(controller.mountedNodeCount, greaterThan(0));
    });

    testWidgets('MzHierarchyView.indexed works identically without copying', (
      tester,
    ) async {
      final controller = MzHierarchyController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 800,
            height: 600,
            child: MzHierarchyView<int>.indexed(
              itemCount: 50,
              itemAt: (i) => i,
              controller: controller,
              keyOf: (i) => 'id-$i',
              parentKeyOf: (i) => i == 0 ? null : 'id-${(i - 1) ~/ 3}',
              nodeBuilder: (ctx, i, info) => _NodeCard(label: 'Node $i'),
            ),
          ),
        ),
      );

      expect(controller.mountedNodeCount, greaterThan(0));
      expect(find.text('Node 0'), findsOneWidget);
    });

    testWidgets('handles zero-size, unbounded, empty, and all edge styles', (
      tester,
    ) async {
      final controller = MzHierarchyController();
      addTearDown(controller.dispose);

      // Zero-size viewport (Center provides loose constraints so shrink = 0x0).
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox.shrink(
              child: MzHierarchyView<(String, String?)>(
                items: const <(String, String?)>[('a', null), ('b', 'a')],
                controller: controller,
                keyOf: (e) => e.$1,
                parentKeyOf: (e) => e.$2,
                nodeBuilder: (ctx, e, info) => Text(e.$1),
              ),
            ),
          ),
        ),
      );
      expect(controller.viewportSize, Size.zero);
      expect(controller.mountedNodeCount, 0);

      // Unbounded constraints + empty dataset.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: UnconstrainedBox(
            child: MzHierarchyView<(String, String?)>(
              items: const <(String, String?)>[],
              controller: controller,
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              nodeBuilder: (ctx, e, info) => Text(e.$1),
            ),
          ),
        ),
      );
      expect(controller.mountedNodeCount, 0);

      // Every edge style + orientation + assistants + secondary edges paints
      // cleanly.
      final richItems = <(String, String?, bool, List<String>)>[
        ('ceo', null, false, const []),
        ('ea', 'ceo', true, const []),
        ('vp1', 'ceo', false, const []),
        ('vp2', 'ceo', false, const []),
        for (var i = 0; i < 6; i++)
          ('ic$i', 'vp1', false, i == 0 ? const <String>['vp2'] : const []),
      ];

      for (final edgeStyle in MzHierarchyEdgeStyle.values) {
        for (final orientation in MzHierarchyOrientation.values) {
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                width: 900,
                height: 700,
                child: MzHierarchyView<(String, String?, bool, List<String>)>(
                  items: richItems,
                  keyOf: (e) => e.$1,
                  parentKeyOf: (e) => e.$2,
                  isAssistant: (e) => e.$3,
                  secondaryParentKeysOf: (e) => e.$4,
                  orientation: orientation,
                  style: MzHierarchyStyle(
                    edgeStyle: edgeStyle,
                    backgroundColor: const Color(0xFFF8FAFC),
                  ),
                  nodeBuilder: (ctx, e, info) => _NodeCard(label: e.$1),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      }
      // Defensive edge painter inputs: primary stroke=0 with secondary edges
      // and malformed dash patterns never throw or loop infinitely.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 600,
            height: 400,
            child: MzHierarchyView<(String, String?, bool, List<String>)>(
              items: richItems,
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              isAssistant: (e) => e.$3,
              secondaryParentKeysOf: (e) => e.$4,
              style: const MzHierarchyStyle(
                edgeStrokeWidth: 0,
                secondaryEdgeDashPattern: <double>[0, -4],
              ),
              nodeBuilder: (ctx, e, info) => _NodeCard(label: e.$1),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'progressively paces widget mounts when animating back out of LOD and '
      'completes with all visible nodes mounted',
      (tester) async {
        final items = _makeOrg(400);
        final controller = MzHierarchyController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 1200,
              height: 800,
              child: MzHierarchyView<(String, String?)>(
                items: items,
                controller: controller,
                keyOf: (e) => e.$1,
                parentKeyOf: (e) => e.$2,
                orientation: MzHierarchyOrientation.compact,
                nodeBuilder: (ctx, item, info) => _NodeCard(label: item.$1),
              ),
            ),
          ),
        );

        // Enter LOD below threshold around viewport center -> 0 mounted cards.
        controller.zoomAt(0.20, const Offset(600, 400));
        await tester.pump();
        expect(controller.isLodActive, isTrue);
        expect(controller.mountedNodeCount, 0);

        // Animate back above LOD threshold: first layout frame mounts at most
        // 16 cards (keeping frame time within 8.33 ms budget), then drains all
        // remaining visible cards over subsequent frames.
        final future = controller.zoomTo(
          0.35,
          focalViewportPoint: const Offset(600, 400),
          duration: const Duration(milliseconds: 120),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(controller.mountedNodeCount, lessThanOrEqualTo(32));

        await tester.pumpAndSettle();
        await future;
        expect(controller.isLodActive, isFalse);
        expect(controller.mountedNodeCount, greaterThan(16));
      },
    );
  });
}
