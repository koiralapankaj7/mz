import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

import 'support/fuzz_seeds.dart';
import 'support/org_chart.dart';

/// Below the LOD threshold people are painted boxes instead of cards. They
/// have to stay as reachable as the cards are.
void main() {
  late MzHierarchyController controller;
  late List<String> tapped;

  setUp(() {
    controller = MzHierarchyController();
    addTearDown(controller.dispose);
    tapped = <String>[];
  });

  MzHierarchyView<Person> chart(
    List<Person> people, {
    bool movable = true,
    MzHierarchyOrientation orientation = MzHierarchyOrientation.topDown,
    String Function(Person)? label,
  }) => MzHierarchyView<Person>(
    items: people,
    keyOf: (p) => p.id,
    parentKeyOf: (p) => p.boss,
    nodeBuilder: personCard,
    controller: controller,
    orientation: orientation,
    panEnabled: movable,
    zoomEnabled: movable,
    onNodeTap: (p, _) => tapped.add(p.id),
    semanticLabelBuilder: label == null ? null : (p, _) => label(p),
  );

  Future<void> zoomOut(WidgetTester tester) async {
    await controller.fitToScreen(maxFitScale: .25, duration: Duration.zero);
    await tester.pumpAndSettle();
    expect(controller.isLodActive, isTrue);
  }

  Rect boxOf(String id) {
    final rect = controller.nodeRectOf(id)!;
    return Rect.fromPoints(
      controller.worldToViewport(rect.topLeft),
      controller.worldToViewport(rect.bottomRight),
    );
  }

  /// The boxes that a screen reader finds, by label.
  Map<String, Rect> readBoxes() => <String, Rect>{
    for (final node
        in find.semantics
            .byPredicate((n) => n.getSemanticsData().label.startsWith('p:'))
            .evaluate())
      node.getSemanticsData().label.substring(2): node.rect,
  };

  testWidgets('A screen reader finds everybody in view', (tester) async {
    final people = org(10, 99);
    await pumpChart(
      tester,
      () => chart(
        people,
        orientation: MzHierarchyOrientation.compact,
        label: (p) => 'p:${p.id}',
      ),
    );
    await zoomOut(tester);

    expect(readBoxes().keys.toSet(), <String>{for (final p in people) p.id});
  });

  testWidgets('What a screen reader finds follows the camera, once it rests', (
    tester,
  ) async {
    final people = org(4);
    var asked = 0;
    await pumpChart(
      tester,
      () => chart(
        people,
        label: (p) {
          asked++;
          return 'p:${p.id}';
        },
      ),
    );
    await zoomOut(tester);

    final drag = await tester.startGesture(const Offset(100, 500));
    await drag.moveBy(const Offset(40, 0));
    await tester.pump();
    asked = 0;
    for (var i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    expect(asked, 0, reason: 'nobody is described anew on the way');

    await drag.up();
    await tester.pumpAndSettle();
    expect(
      readBoxes()['root'],
      within<Rect>(distance: 0.01, from: boxOf('root')),
    );

    tester.semantics.tap(find.semantics.byLabel('p:root'));
    await tester.pumpAndSettle();
    expect(tapped, <String>['root']);
  });

  for (final MapEntry(key: name, value: interrupt)
      in <String, void Function(MzHierarchyController)>{
        'by staying where it is': (c) => c.setTransform(panOffset: c.panOffset),
        'by a zoom to the zoom it has': (c) =>
            c.zoomAt(c.zoomScale, const Offset(400, 300)),
        'by a flight to where it is': (c) => c
            .zoomTo(c.zoomScale, focalViewportPoint: const Offset(400, 300))
            .ignore(),
      }.entries) {
    testWidgets('A screen reader finds everybody after a flight ended $name', (
      tester,
    ) async {
      final people = org(60, 2);
      await pumpChart(tester, () => chart(people, label: (p) => 'p:${p.id}'));
      controller.setTransform(zoomScale: .2);
      await controller.centerOn('c30', duration: Duration.zero);
      await tester.pumpAndSettle();

      controller.centerOn('c34').ignore();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      interrupt(controller);
      await tester.pumpAndSettle();

      final read = readBoxes();
      expect(read, contains('c30'));
      read.forEach(
        (id, box) => expect(box, within<Rect>(distance: 0.01, from: boxOf(id))),
      );
    });
  }

  testWidgets('Labels that depend on app state are read as they are now', (
    tester,
  ) async {
    final people = org(4);
    var state = 'free';
    final update = await pumpChart(
      tester,
      () => chart(people, label: (p) => '${p.id} $state'),
    );
    await zoomOut(tester);
    expect(find.semantics.byLabel('root free'), findsOne);

    update(() => state = 'busy');
    await tester.pumpAndSettle();
    expect(find.semantics.byLabel('root busy'), findsOne);
  });

  for (final movable in <bool>[true, false]) {
    testWidgets('A tap opens the person, movable: $movable', (tester) async {
      final people = org(4);
      await pumpChart(tester, () => chart(people, movable: movable));
      await zoomOut(tester);

      await tester.tapAt(boxOf('c2').center);
      await tester.pumpAndSettle();
      expect(tapped, <String>['c2']);
    });
  }

  testWidgets('What is no tap on a card is none on a box', (tester) async {
    final people = org(4);
    await pumpChart(tester, () => chart(people));
    await zoomOut(tester);
    final root = boxOf('root').center;

    await tester.tapAt(
      root,
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(tapped, isEmpty, reason: 'right click');

    final moving = await tester.startGesture(root - const Offset(150, 0));
    final resting = await tester.startGesture(root, pointer: 77);
    for (var i = 0; i < 10; i++) {
      await moving.moveBy(const Offset(4, 0));
      await tester.pump();
    }
    await resting.up();
    await moving.up();
    await tester.pumpAndSettle();
    expect(tapped, isEmpty, reason: 'pinch with a resting finger');

    await zoomOut(tester);
    final drag = await tester.startGesture(boxOf('root').center);
    for (final dx in <double>[20, 20, 20, -20, -20, -20]) {
      await drag.moveBy(Offset(dx, 0));
      await tester.pump();
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(tapped, isEmpty, reason: 'drag back to where it began');
  });

  testWidgets('A tap beside the boxes is left to the page around the chart', (
    tester,
  ) async {
    final people = org(4);
    var pageTaps = 0;
    await pumpChart(
      tester,
      () => GestureDetector(onTap: () => pageTaps++, child: chart(people)),
    );
    await zoomOut(tester);

    await tester.tapAt(const Offset(20, 580));
    await tester.pumpAndSettle();
    expect(pageTaps, 1);

    await tester.tapAt(boxOf('root').center);
    await tester.pumpAndSettle();
    expect(pageTaps, 1);
    expect(tapped, <String>['root']);
  });

  for (final seed in fuzzSeeds(10)) {
    testWidgets('Everybody in view can be read and tapped, seed $seed', (
      tester,
    ) async {
      final random = math.Random(seed);
      final people = org(6 + random.nextInt(8), 40 + random.nextInt(40));
      await pumpChart(
        tester,
        () => chart(
          people,
          orientation: MzHierarchyOrientation.compact,
          label: (p) => 'p:${p.id}',
        ),
      );
      const screen = Rect.fromLTWH(0, 0, 800, 600);

      for (var step = 0; step < 6; step++) {
        final scale = 0.1 + random.nextDouble() * 0.15;
        final somebody = people[random.nextInt(people.length)].id;
        controller
            .centerOn(
              somebody,
              targetScale: scale,
              duration: Duration(milliseconds: random.nextInt(2) * 100),
            )
            .ignore();
        await tester.pumpAndSettle();

        final inView = <String, Rect>{
          for (final p in people)
            if (boxOf(p.id).overlaps(screen)) p.id: boxOf(p.id),
        };
        final read = readBoxes();
        expect(read.keys.toSet(), inView.keys.toSet(), reason: 'step $step');

        final at = Offset(random.nextDouble() * 800, random.nextDouble() * 600);
        for (final point in <Offset>[at, boxOf(somebody).center]) {
          tapped.clear();
          await tester.tapAt(point);
          await tester.pumpAndSettle();
          expect(tapped, <String>[
            for (final MapEntry(:key, :value) in inView.entries)
              if (value.contains(point)) key,
          ], reason: 'step $step');
        }
      }
    });
  }
}
